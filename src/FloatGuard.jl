# ═══════════════════════════════════════════════════════════════════════════
#  FloatGuard — Aritmética auto-monitorada com LIMITE DE ERRO REAL
#
#  Diferença fundamental sobre a versão anterior:
#    ANTES: λ_damage era um contador inventado (entropia "fictícia")
#    AGORA: λ_damage = |payload - exact| — ERRO ABSOLUTO REAL medido
#           contra ground truth em BigFloat (256 bits)
#
#  Mitigação: quando R* ≤ 1 (orçamento estourado), o payload é
#  RECALCULADO a partir do ground truth — obtendo a melhor aproximação
#  possível em precisão T. λ_damage cai do erro acumulado para o
#  arredondamento final (redução real e mensurável).
#
#  Orçamento λ_adapt: herança RELATIVA (margem min dos operandos aplicada
#  à magnitude do resultado) — um orçamento absoluto seria factível apenas
#  para |x| < λ_adapt/u, impossível em cadeias que crescem.
# ═══════════════════════════════════════════════════════════════════════════
module FloatGuard

export ResilientNum, r_star, mitigar_colapso

"""
Precisão do ground truth BigFloat. 256 bits é >> 53 bits do Float64,
garantindo que |payload - exact| mede o erro Float64 com margem desprezível.
"""
const BIG_PRECISION = 256

"""
    ResilientNum{T<:AbstractFloat}

Número resiliente com limite de erro **real**.

| Campo | Tipo | Significado |
|-------|------|-------------|
| `payload` | `T` | melhor aproximação em precisão T |
| `exact` | `BigFloat` | valor em alta precisão (ground truth) |
| `origin_track` | `UInt64` | resíduo de origem ω |
| `λ_damage` | `Float64` | **erro absoluto real**: `|payload - exact|` |
| `λ_adapt` | `Float64` | orçamento de erro — herda a **margem relativa** min dos operandos aplicada à magnitude do resultado |

`R* = λ_adapt / λ_damage` — estável sse `R* > 1`.
Pós-mitigação, `λ_damage ≤ u·|exact|` (melhor Float64 possível) e a margem
relativa `r = λ_adapt/|exact|` é invariante, logo `R* ≥ r/u` — factível
sempre que `r > u` (orçamento pede menos que a precisão da máquina).
"""
struct ResilientNum{T<:AbstractFloat} <: Number
    payload::T
    exact::BigFloat
    origin_track::UInt64
    λ_damage::Float64
    λ_adapt::Float64
end

"""
    r_star(n) -> Float64

Índice de resiliência `R* = λ_adapt / λ_damage`.
`R* > 1`: erro dentro do orçamento. `R* ≤ 1`: orçamento estourado.
`λ_damage == 0` → `R* = Inf` (entrada exata ou resultado exato).
"""
r_star(n::ResilientNum) = n.λ_adapt / n.λ_damage

# ── Construtor conveniente: entrada exata (λ_damage = 0) ────────────────────
function ResilientNum{T}(v::Real, ω::Integer, la::Real) where {T<:AbstractFloat}
    tv = T(v)
    ex = setprecision(BigFloat, BIG_PRECISION) do
        big(tv)
    end
    return ResilientNum{T}(tv, ex, UInt64(ω), 0.0, Float64(la))
end

# ── Orçamento de erro (herança RELATIVA) ────────────────────────────────────
# Correção de viabilidade: um orçamento ABSOLUTO λ_adapt é impossível de
# manter para valores grandes — o melhor Float64 já tem erro u·|x|
# (u = 2⁻⁵³ ≈ 1.1e-16); se |x| > λ_adapt/u, R* > 1 nunca seria alcançável.
# O orçamento herda a MARGEM RELATIVA do operando mais apertada e aplica-a
# à magnitude do resultado (como rtol em análise numérica):
#
#   λ_adapt,C = min(λ_adapt,A/|exact_A|, λ_adapt,B/|exact_B|) · |exact_C|
#
# Invariante: a margem relativa r = λ_adapt/|exact| nunca degrada (min()),
# então pós-mitigação R* ≥ r/u ≫ 1 sempre que r > u (orçamento factível).
const BUDGET_FLOOR = floatmin(Float64)   # ~2.2e-308: piso anti-divisão-por-zero

@inline _rel_margin(la::Float64, ex::BigFloat) = la / max(abs(ex), BUDGET_FLOOR)

function _inherit_budget(laA::Float64, exA::BigFloat,
                         laB::Float64, exB::BigFloat, exC::BigFloat)
    r = min(_rel_margin(laA, exA), _rel_margin(laB, exB))
    mag = abs(exC)
    # Clamp: r limitado para que r·mag caiba em Float64 (evita overflow
    # quando operandos são minúsculos e resultado é enorme)
    lim = floatmax(Float64) / max(mag, BUDGET_FLOOR)
    r = isfinite(r) ? min(r, lim) : lim
    la_c = r * mag
    # Piso BUDGET_FLOOR evita la = 0 (envenenaria operações futuras);
    # fallback max() cobre mag = 0/Inf (la sempre positivo e finito).
    return (isfinite(la_c) && la_c > 0) ? max(la_c, BUDGET_FLOOR) : max(laA, laB)
end

# ── Erro real ───────────────────────────────────────────────────────────────
@inline function _real_error(v::T, exact::BigFloat) where {T<:AbstractFloat}
    # Inf consistente (mesmo sinal): resultado correto, sem erro
    if isinf(v) && isinf(exact) && sign(v) == sign(exact)
        return 0.0
    end
    # NaN consistente: resultado indefinido mas consistente
    if isnan(v) && isnan(exact)
        return 0.0
    end
    (isfinite(v) && isfinite(exact)) || return Inf
    return Float64(abs(big(v) - exact))
end

# ── Mitigação: recálculo a partir do ground truth ──────────────────────────
"""
    mitigar_colapso(C::ResilientNum) -> ResilientNum

Recalcula o payload a partir do ground truth `exact`:

1. `v_best = T(exact)` — a **melhor aproximação possível** em precisão T
2. `λ_damage = |v_best - exact|` — apenas o arredondamento final

Resultados:
- **payload melhora** (fica mais próximo do valor verdadeiro)
- **λ_damage cai** do erro acumulado para o arredondamento final
- **R* é restaurado** (T(exact) é ótimo ⇒ λ_damage novo ≤ antigo)

Nunca piora: se `T(exact)` não reduzir o erro, retorna `C` inalterado.
"""
function mitigar_colapso(C::ResilientNum{T}) where {T<:AbstractFloat}
    isfinite(C.exact) || return C          # Inf/NaN: não dá para melhorar
    v_best = T(C.exact)                    # melhor aproximação em T
    ld_new = _real_error(v_best, C.exact)
    ld_new <= C.λ_damage || return C       # só aplica se melhorar
    return ResilientNum{T}(v_best, C.exact, C.origin_track, ld_new, C.λ_adapt)
end

@inline function _finish(C::ResilientNum{T}) where {T<:AbstractFloat}
    return r_star(C) <= 1.0 ? mitigar_colapso(C) : C
end

# ── Operadores aritméticos ──────────────────────────────────────────────────
import Base: +, -, *, /

"""
Soma: `λ_damage = |(a+b)_float - (a+b)_exact|` — erro absoluto real.
ω evolui por XOR.
"""
function +(A::ResilientNum{T}, B::ResilientNum{T}) where {T<:AbstractFloat}
    v_c = A.payload + B.payload
    exact_c = setprecision(BigFloat, BIG_PRECISION) do
        A.exact + B.exact
    end
    ld_c = _real_error(v_c, exact_c)
    ω_c = A.origin_track ⊻ B.origin_track
    la_c = _inherit_budget(A.λ_adapt, A.exact, B.λ_adapt, B.exact, exact_c)
    return _finish(ResilientNum{T}(v_c, exact_c, ω_c, ld_c, la_c))
end

"""
Subtração: captura natural do cancelamento catastrófico — o erro absoluto
do resultado pequeno reflete o arredondamento real. ω: trança `ω_A ⊻ ¬ω_B`.
"""
function -(A::ResilientNum{T}, B::ResilientNum{T}) where {T<:AbstractFloat}
    v_c = A.payload - B.payload
    exact_c = setprecision(BigFloat, BIG_PRECISION) do
        A.exact - B.exact
    end
    ld_c = _real_error(v_c, exact_c)
    ω_c = A.origin_track ⊻ ~B.origin_track
    la_c = _inherit_budget(A.λ_adapt, A.exact, B.λ_adapt, B.exact, exact_c)
    return _finish(ResilientNum{T}(v_c, exact_c, ω_c, ld_c, la_c))
end

"""
Multiplicação: erro propaga proporcionalmente aos operandos.
ω acumula geometricamente (soma UInt64 com wrap-around).
"""
function *(A::ResilientNum{T}, B::ResilientNum{T}) where {T<:AbstractFloat}
    v_c = A.payload * B.payload
    exact_c = setprecision(BigFloat, BIG_PRECISION) do
        A.exact * B.exact
    end
    ld_c = _real_error(v_c, exact_c)
    ω_c = A.origin_track + B.origin_track
    la_c = _inherit_budget(A.λ_adapt, A.exact, B.λ_adapt, B.exact, exact_c)
    return _finish(ResilientNum{T}(v_c, exact_c, ω_c, ld_c, la_c))
end

"""
Divisão: erro amplificado por denominadores pequenos.
Divisão por zero com `exact ≠ 0`: payload = ±Inf, mas a mitigação
**recupera** o melhor Float64 do resultado verdadeiro.
ω evolui multiplicativamente mód 2⁶⁴ (inversível).
"""
function /(A::ResilientNum{T}, B::ResilientNum{T}) where {T<:AbstractFloat}
    v_c = A.payload / B.payload
    exact_c = setprecision(BigFloat, BIG_PRECISION) do
        A.exact / B.exact
    end
    ld_c = _real_error(v_c, exact_c)
    ω_B = big(B.origin_track | 0x01)
    ω_c = UInt64(mod(big(A.origin_track) * invmod(ω_B, big(2)^64), big(2)^64))
    la_c = _inherit_budget(A.λ_adapt, A.exact, B.λ_adapt, B.exact, exact_c)
    return _finish(ResilientNum{T}(v_c, exact_c, ω_c, ld_c, la_c))
end

end # module
