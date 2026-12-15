# ═══════════════════════════════════════════════════════════════════════════
#  diagnostics.jl — modo diagnóstico do FloatGuard (ROADMAP #2)
#
#  Ferramenta para rodar em código LEGADO sem mudá-lo:
#
#      y = @fg_monitor begin
#          x = 100/3
#          x + 1e-15          # ← 1e-15 some silenciosamente aqui
#      end
#      fg_report()            # "N valores foram perdidos silenciosamente"
#
#  O macro reescreve AST: +, -, *, / (e +=, -=, *=, /=) viram
#  `fg_arith(op, a, b)`, que:
#    1. roda a operação IEEE nativa (o código legado se comporta igual);
#    2. refaz a conta em ground truth Double64 e compara;
#    3. registra evento se o resultado iguala um dos operandos mas o
#       exact difere → **valor silenciosamente perdido** (`x + ε == x`);
#    4. para operandos ResilientNum, registra mitigação (payload corrigido
#       vs naive) e violação de contrato `R* ≤ 1`.
#
#  Nada é destrutivo: o valor retornado é o mesmo que o código nativo
#  produziria — só se observa e se relata.
# ═══════════════════════════════════════════════════════════════════════════

export @fg_monitor, fg_report, fg_events, fg_reset

"""Um evento observado pelo modo diagnóstico."""
struct FGEvent
    kind::Symbol      # :silent_loss | :mitigation | :rstar
    op::Symbol        # + - * /
    detail::String
end

const _FG_EVENTS = FGEvent[]
const _FG_COUNT = Ref(0)

"""Limpa o coletor de eventos e o contador de operações."""
fg_reset() = (empty!(_FG_EVENTS); _FG_COUNT[] = 0; nothing)

"""Cópia dos eventos observados desde o último `fg_reset()`."""
fg_events() = copy(_FG_EVENTS)

_record(kind::Symbol, op::Symbol, detail::String) =
    push!(_FG_EVENTS, FGEvent(kind, op, detail))

# ── núcleo: uma operação observada ──────────────────────────────────────────

_dd64(x::AbstractFloat) = Double64(x)
_dd64(x::Integer) = Double64(x)

# Literal puro operando com ResilientNum: sem regra de promoção no código
# legado (daria erro). No monitor, o literal vira um ResilientNum exato
# (λ_damage = 0) com orçamento generoso (r = 200) — o `min()` da margem
# com o lado resiliente sempre domina, então o comportamento é neutro.
_to_resilient(x::ResilientNum) = x
_to_resilient(x::Real) = begin
    v = Float64(x)
    ResilientNum{Float64,Double64}(v, Double64(v), UInt64(0), 0.0,
                                   200.0 * max(abs(v), 1.0))
end

function _fg_exact(op::Symbol, a::Double64, b::Double64)
    op === :(+) && return a + b
    op === :(-) && return a - b
    op === :(*) && return a * b
    return a / b
end

"""
    fg_arith(op, a, b)

Operação `a op b` com observação. Para números puros: retorna o resultado
IEEE nativo idêntico ao do código sem monitoramento, registrando
`:silent_loss` quando `a op b == a` (ou `== b`) mas o exact difere.
Para `ResilientNum`: executa a operação resiliente e registra `:mitigation`
(payload corrigido difere do naive) e `:rstar` (contrato `R* ≤ 1` violado).
"""
function fg_arith(op::Symbol, a, b)
    _FG_COUNT[] += 1
    if a isa ResilientNum || b isa ResilientNum
        return _fg_resilient(op, a, b)
    end
    # ── caminho puro: comportamento idêntico ao código sem monitoramento ──
    pa, pb = float(a), float(b)
    pc = getfield(Base, op)(pa, pb)
    if isfinite(pc) && (pc == pa || pc == pb)
        lost = _fg_exact(op, _dd64(pa), _dd64(pb)) - Double64(pc)
        if !iszero(lost) && isfinite(lost)
            _record(:silent_loss, op,
                    "$pa $op $pb = $pc  (perdido: $(Float64(lost.hi)))")
        end
    end
    return pc
end

function _fg_resilient(op::Symbol, a, b)
    aR = a isa ResilientNum ? a : _to_resilient(a)
    bR = b isa ResilientNum ? b : _to_resilient(b)
    c = getfield(Base, op)(aR, bR)        # operação resiliente real
    pa = aR.payload
    pb = bR.payload
    naive = getfield(Base, op)(pa, pb)
    # Mitigação detectada: o payload resiliente difere do IEEE nativo
    # (a mitigação recalculou a partir do ground truth — inclusive quando
    # o naive daria Inf/NaN e a mitigação recuperou um finito).
    if c.payload != naive
        _record(:mitigation, op,
                "naive=$naive → resiliente=$(c.payload)  (payload corrigido)")
    end
    # Contrato: R* = λ_adapt/λ_damage deve permanecer > 1 após a operação.
    if c.λ_damage > 0 && (c.λ_adapt / c.λ_damage) <= 1
        _record(:rstar, op,
                "R*=$(c.λ_adapt / c.λ_damage) ≤ 1  (λ_damage=$(c.λ_damage))")
    end
    return c
end

# ── reescrita do AST ────────────────────────────────────────────────────────

const _FG_OPS = (:+, :-, :*, :/)
const _FG_AUGOPS = Dict(Symbol("+=") => :+, Symbol("-=") => :-,
                        Symbol("*=") => :*, Symbol("/=") => :/)

function _fg_rewrite(ex)
    ex isa Expr || return ex
    # a op b  →  fg_arith(op, a', b')
    if ex.head === :call && length(ex.args) == 3 &&
       ex.args[1] isa Symbol && ex.args[1] in _FG_OPS
        return :(FloatGuard.fg_arith($(QuoteNode(ex.args[1])),
                                     $(_fg_rewrite(ex.args[2])),
                                     $(_fg_rewrite(ex.args[3]))))
    end
    # x op= b  →  x = fg_arith(op, x, b')
    if haskey(_FG_AUGOPS, ex.head) && length(ex.args) == 2
        op = _FG_AUGOPS[ex.head]
        lhs = ex.args[1]
        return Expr(:(=), lhs,
                    :(FloatGuard.fg_arith($(QuoteNode(op)), $lhs,
                                          $(_fg_rewrite(ex.args[2])))))
    end
    return Expr(ex.head, map(_fg_rewrite, ex.args)...)
end

"""
    @fg_monitor expr

Envolve `expr` reescrevendo `+ - * /` (e `+= -= *= /=`) para observar
perda silenciosa de precisão e mitigações. Retorna o valor de `expr`
(idêntico ao sem monitoramento) e imprime `fg_report()` ao final.

```julia
y = @fg_monitor begin
    x = 100/3
    x + 1e-15        # x + ε == x → valor perdido silenciosamente
end
```
"""
macro fg_monitor(ex)
    rewritten = _fg_rewrite(ex)
    result = gensym(:fg_result)
    quote
        FloatGuard.fg_reset()
        $result = $(esc(rewritten))
        FloatGuard.fg_report()
        $result
    end
end

# ── relatório ───────────────────────────────────────────────────────────────

"""
    fg_report([io]) -> (lost, mitigation, rstar)

Imprime o relatório do modo diagnóstico e devolve a contagem de eventos
por tipo. `lost` = valores silenciosamente perdidos.
"""
function fg_report(io::IO = stdout)
    lost = count(e -> e.kind === :silent_loss, _FG_EVENTS)
    mitig = count(e -> e.kind === :mitigation, _FG_EVENTS)
    rstar = count(e -> e.kind === :rstar, _FG_EVENTS)
    println(io, "─"^66)
    println(io, "  Relatório FloatGuard (modo diagnóstico)")
    println(io, "  $(_FG_COUNT[]) operações monitoradas · ",
            "$lost valor(es) perdido(s) silenciosamente · ",
            "$mitig mitigações · $rstar violação(ões) de R* ≤ 1")
    if !isempty(_FG_EVENTS)
        println(io, "─"^66)
        for e in _FG_EVENTS
            println(io, "  [", e.kind, "] ", e.op, " → ", e.detail)
        end
    elseif _FG_COUNT[] > 0
        println(io, "  ✓ nenhum evento: nenhuma perda silenciosa detectada")
    end
    println(io, "─"^66)
    return (lost = lost, mitigation = mitig, rstar = rstar)
end
