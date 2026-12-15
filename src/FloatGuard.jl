# ═══════════════════════════════════════════════════════════════════════════
#  FloatGuard — Aritmética auto-monitorada com LIMITE DE ERRO REAL
#
#  λ_damage = |payload - exact| — ERRO ABSOLUTO REAL medido contra um
#  ground truth. Dois backends (tipo paramétrico E):
#
#    E = Double64 (DEFAULT) — double-double (2×Float64, ~106 bits, ~1e-32)
#        Rápido: sem alocação, TwoSum/TwoProd com FMA. Custo ~5-10× Float64
#        (vs ~100× do BigFloat). Precisão sete ordens acima do erro Float64
#        (u = 2⁻⁵³ ≈ 1e-16) que o λ_damage precisa medir.
#
#    E = BigFloat (256 bits) — validação de referência nos testes.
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

include("double64.jl")
using .Double64Module: Double64

export ResilientNum, r_star, mitigar_colapso, Double64
"""
Precisão do ground truth BigFloat (backend de validação). 256 bits é
>> 53 bits do Float64, e >> 106 bits do Double64.
"""
const BIG_PRECISION = 256

"""
Backend padrão do ground truth: double-double (~1e-32, rápido).
Troque para `BigFloat` construindo com o 5º argumento tipo explícito:
`ResilientNum{Float64,BigFloat}(v, ex, ω, ld, la)`.
"""
const DEFAULT_BACKEND = Double64

"""
    ResilientNum{T<:AbstractFloat, E<:Number}

Número resiliente com limite de erro **real**.

| Campo | Tipo | Significado |
|-------|------|-------------|
| `payload` | `T` | melhor aproximação em precisão T |
| `exact` | `E` | valor em alta precisão (ground truth: `Double64` ou `BigFloat`) |
| `origin_track` | `UInt64` | resíduo de origem ω |
| `λ_damage` | `Float64` | **erro absoluto real**: `|payload - exact|` |
| `λ_adapt` | `Float64` | orçamento de erro — herda a **margem relativa** min dos operandos aplicada à magnitude do resultado |

`R* = λ_adapt / λ_damage` — estável sse `R* > 1`.
Pós-mitigação, `λ_damage ≤ u·|exact|` (melhor Float64 possível) e a margem
relativa `r = λ_adapt/|exact|` é invariante, logo `R* ≥ r/u` — factível
sempre que `r > u` (orçamento pede menos que a precisão da máquina).

Com `E = Double64`, `λ_damage` mede o erro com incerteza relativa ~1e-32
(vs ~1e-76 do BigFloat) — desprezível frente ao u = 2⁻⁵³ que ele monitora.
"""
struct ResilientNum{T<:AbstractFloat, E<:Number} <: Number
    payload::T
    exact::E
    origin_track::UInt64
    λ_damage::Float64
    λ_adapt::Float64
end

# ── Construtores ─────────────────────────────────────────────────────────────
_exact_from(::Type{BigFloat}, v::AbstractFloat) =
    setprecision(BigFloat, BIG_PRECISION) do
        big(v)
    end
_exact_from(::Type{Double64}, v::AbstractFloat) = Double64(v)  # exato: lo = 0

"""Backend explícito: `ResilientNum{T,E}(v, ω, la)` — entrada exata (λ_damage = 0)."""
function ResilientNum{T,E}(v::Real, ω::Integer, la::Real) where {T<:AbstractFloat, E}
    tv = T(v)
    ex = _exact_from(E, tv)
    return ResilientNum{T,E}(tv, ex, UInt64(ω), 0.0, Float64(la))
end

"""Backend padrão (`Double64`): `ResilientNum{T}(v, ω, la)` — entrada exata."""
ResilientNum{T}(v::Real, ω::Integer, la::Real) where {T<:AbstractFloat} =
    ResilientNum{T,DEFAULT_BACKEND}(v, ω, la)

"""Estado arbitrário (payload, exact, ω, λ_damage, λ_adapt) com backend explícito."""
function ResilientNum{T}(payload::Real, exact::E, ω, ld, la) where {T<:AbstractFloat, E}
    return ResilientNum{T,E}(payload, exact, ω, ld, la)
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
@inline _rel_margin(la::Float64, ex::Double64) = la / max(abs(ex), Double64(BUDGET_FLOOR))

function _inherit_budget(laA::Float64, exA, laB::Float64, exB, exC)
    r = min(_rel_margin(laA, exA), _rel_margin(laB, exB))
    mag = abs(exC)
    # Clamp: r limitado para que r·mag caiba em Float64 (evita overflow
    # quando operandos são minúsculos e resultado é enorme).
    # Nota: em Float64 (não dd) — floatmax/x em dd transbordaria no
    # produto intermediário do resíduo da divisão (Inf·y → NaN).
    lim = floatmax(Float64) / max(Float64(mag), BUDGET_FLOOR)
    r = isfinite(r) ? min(r, lim) : lim
    la_c = r * mag
    # Piso BUDGET_FLOOR evita la = 0 (envenenaria operações futuras);
    # fallback max() cobre mag = 0/Inf (la sempre positivo e finito).
    return (isfinite(la_c) && la_c > 0) ? Float64(max(la_c, BUDGET_FLOOR)) :
           max(laA, laB)
end

# ── Operações exatas nos dois backends ──────────────────────────────────────
@inline _ex_add(a::BigFloat, b::BigFloat) = setprecision(BigFloat, BIG_PRECISION) do
    a + b
end
@inline _ex_sub(a::BigFloat, b::BigFloat) = setprecision(BigFloat, BIG_PRECISION) do
    a - b
end
@inline _ex_mul(a::BigFloat, b::BigFloat) = setprecision(BigFloat, BIG_PRECISION) do
    a * b
end
@inline _ex_div(a::BigFloat, b::BigFloat) = setprecision(BigFloat, BIG_PRECISION) do
    a / b
end
@inline _ex_add(a::Double64, b::Double64) = a + b
@inline _ex_sub(a::Double64, b::Double64) = a - b
@inline _ex_mul(a::Double64, b::Double64) = a * b
@inline _ex_div(a::Double64, b::Double64) = a / b

# ── Erro real ───────────────────────────────────────────────────────────────
@inline function _real_error(v::T, exact::E) where {T<:AbstractFloat,
                                                    E<:Union{BigFloat,Double64}}
    # Inf consistente (mesmo sinal): resultado correto, sem erro
    if isinf(v) && isinf(exact) && sign(v) == sign(exact)
        return 0.0
    end
    # NaN consistente: resultado indefinido mas consistente
    if isnan(v) && isnan(exact)
        return 0.0
    end
    (isfinite(v) && isfinite(exact)) || return Inf
    return _absdiff_f64(v, exact)
end

_absdiff_f64(v::AbstractFloat, e::BigFloat) = Float64(abs(big(v) - e))
# Caminho rápido: subtração dd é exata até ~1e-32 — sem BigFloat no hot path
_absdiff_f64(v::AbstractFloat, e::Double64) = Float64(abs(Double64(v) - e))

# ── Mitigação: recálculo a partir do ground truth ──────────────────────────
"""
    mitigar_colapso(C::ResilientNum) -> ResilientNum

Recalcula o payload a partir do ground truth `exact`:

1. `v_best = T(big(exact))` — a **melhor aproximação possível** em precisão T
   (arredondamento único via BigFloat, mesmo no backend Double64)
2. `λ_damage = |v_best - exact|` — apenas o arredondamento final

Resultados:
- **payload melhora** (fica mais próximo do valor verdadeiro)
- **λ_damage cai** do erro acumulado para o arredondamento final
- **R* é restaurado** (T(exact) é ótimo ⇒ λ_damage novo ≤ antigo)

Nunca piora: se `T(exact)` não reduzir o erro, retorna `C` inalterado.
"""
function mitigar_colapso(C::ResilientNum{T,E}) where {T<:AbstractFloat, E}
    isfinite(C.exact) || return C          # Inf/NaN: não dá para melhorar
    v_best = T(big(C.exact))               # melhor aproximação em T (1º arred.)
    ld_new = _real_error(v_best, C.exact)
    ld_new <= C.λ_damage || return C       # só aplica se melhorar
    return ResilientNum{T,E}(v_best, C.exact, C.origin_track, ld_new, C.λ_adapt)
end

@inline function _finish(C::ResilientNum{T,E}) where {T<:AbstractFloat, E}
    return r_star(C) <= 1.0 ? mitigar_colapso(C) : C
end

"""
    r_star(n) -> Float64

Índice de resiliência `R* = λ_adapt / λ_damage`.
`R* > 1`: erro dentro do orçamento. `R* ≤ 1`: orçamento estourado.
`λ_damage == 0` → `R* = Inf` (entrada exata ou resultado exato).
"""
r_star(n::ResilientNum) = n.λ_adapt / n.λ_damage

# ── Operadores aritméticos ──────────────────────────────────────────────────
import Base: +, -, *, /

"""
Soma: `λ_damage = |(a+b)_float - (a+b)_exact|` — erro absoluto real.
ω evolui por XOR.
"""
function +(A::ResilientNum{T,E}, B::ResilientNum{T,E}) where {T<:AbstractFloat, E}
    v_c = A.payload + B.payload
    exact_c = _ex_add(A.exact, B.exact)
    ld_c = _real_error(v_c, exact_c)
    ω_c = A.origin_track ⊻ B.origin_track
    la_c = _inherit_budget(A.λ_adapt, A.exact, B.λ_adapt, B.exact, exact_c)
    return _finish(ResilientNum{T,E}(v_c, exact_c, ω_c, ld_c, la_c))
end

"""
Subtração: captura natural do cancelamento catastrófico — o erro absoluto
do resultado pequeno reflete o arredondamento real. ω: trança `ω_A ⊻ ¬ω_B`.
"""
function -(A::ResilientNum{T,E}, B::ResilientNum{T,E}) where {T<:AbstractFloat, E}
    v_c = A.payload - B.payload
    exact_c = _ex_sub(A.exact, B.exact)
    ld_c = _real_error(v_c, exact_c)
    ω_c = A.origin_track ⊻ ~B.origin_track
    la_c = _inherit_budget(A.λ_adapt, A.exact, B.λ_adapt, B.exact, exact_c)
    return _finish(ResilientNum{T,E}(v_c, exact_c, ω_c, ld_c, la_c))
end

"""
Multiplicação: erro propaga proporcionalmente aos operandos.
ω acumula geometricamente (soma UInt64 com wrap-around).
"""
function *(A::ResilientNum{T,E}, B::ResilientNum{T,E}) where {T<:AbstractFloat, E}
    v_c = A.payload * B.payload
    exact_c = _ex_mul(A.exact, B.exact)
    ld_c = _real_error(v_c, exact_c)
    ω_c = A.origin_track + B.origin_track
    la_c = _inherit_budget(A.λ_adapt, A.exact, B.λ_adapt, B.exact, exact_c)
    return _finish(ResilientNum{T,E}(v_c, exact_c, ω_c, ld_c, la_c))
end

"""
Divisão: erro amplificado por denominadores pequenos.
Divisão por zero com `exact ≠ 0`: payload = ±Inf, mas a mitigação
**recupera** o melhor Float64 do resultado verdadeiro.
ω evolui multiplicativamente mód 2⁶⁴ (inversível).
"""
function /(A::ResilientNum{T,E}, B::ResilientNum{T,E}) where {T<:AbstractFloat, E}
    v_c = A.payload / B.payload
    exact_c = _ex_div(A.exact, B.exact)
    ld_c = _real_error(v_c, exact_c)
    ω_B = big(B.origin_track | 0x01)
    ω_c = UInt64(mod(big(A.origin_track) * invmod(ω_B, big(2)^64), big(2)^64))
    la_c = _inherit_budget(A.λ_adapt, A.exact, B.λ_adapt, B.exact, exact_c)
    return _finish(ResilientNum{T,E}(v_c, exact_c, ω_c, ld_c, la_c))
end

include("diagnostics.jl")

end # module
