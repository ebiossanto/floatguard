# ═══════════════════════════════════════════════════════════════════════════
#  Double64 — ground truth em double-double (2×Float64, ~106 bits ≈ 32 dígitos)
#
#  Backend RÁPIDO do FloatGuard: em vez de BigFloat (MPFR, ~100× mais lento),
#  o valor exato é representado como hi + lo (soma exata de dois Float64).
#  Precisão relativa ~1e-32 — sete ordens de grandeza acima do erro Float64
#  (u = 2⁻⁵³ ≈ 1e-16) que o λ_damage precisa medir.
#
#  Algoritmos: TwoSum / TwoProd (fma) de Knuth & Jeannerod–Muller–Tisseur.
#  Invariante: |lo| ≤ ulp(hi)/2 (renormalização).
# ═══════════════════════════════════════════════════════════════════════════
module Double64Module

export Double64

struct Double64 <: AbstractFloat
    hi::Float64
    lo::Float64
end

# ── Renormalização ──────────────────────────────────────────────────────────
@inline function _renorm(s::Float64, e::Float64)
    hi = s + e
    lo = e - (hi - s)
    return Double64(hi, lo)
end

# ── TwoSum / TwoProd ────────────────────────────────────────────────────────
@inline function _two_sum(a::Float64, b::Float64)
    s = a + b
    bb = s - a
    aa = s - bb
    return s, (a - aa) + (b - bb)
end

@inline function _two_prod(a::Float64, b::Float64)
    p = a * b
    return p, fma(a, b, -p)
end

# ── Aritmética ──────────────────────────────────────────────────────────────
function Base.:+(a::Double64, b::Double64)
    s, e = _two_sum(a.hi, b.hi)
    return _renorm(s, e + (a.lo + b.lo))
end

Base.:-(a::Double64, b::Double64) = a + (-b)
Base.:-(a::Double64) = Double64(-a.hi, -a.lo)

function Base.:*(a::Double64, b::Double64)
    p, e = _two_prod(a.hi, b.hi)
    e = muladd(a.hi, b.lo, muladd(a.lo, b.hi, e))
    return _renorm(p, e)
end

function Base.:/(a::Double64, b::Double64)
    # Divisão IEEE por zero: ±Inf com sinal correto (ou NaN em 0/0)
    if iszero(b.hi)
        (isnan(a.hi) || iszero(a.hi)) && return Double64(NaN, 0.0)
        s = copysign(Inf, a.hi) * copysign(1.0, b.hi)
        return Double64(s, 0.0)
    end
    p = a.hi / b.hi                       # cota principal (1ª aproximação)
    # Overflow/NaN/Inf/0 do quociente: retorna o IEEE direto (senão o
    # refinamento do resíduo produziria NaN indevido: Inf - Inf)
    (isnan(p) || isinf(p)) && return Double64(p, 0.0)
    # Resíduo r = a - p·b em dd; uma etapa extra leva o erro a ~1e-32
    r = a - Double64(p, 0.0) * b
    # p·b pode transbordar no intermediário quando a ≈ floatmax (ex.:
    # floatmax/1.5) — nesse caso a cota principal já é suficiente
    isfinite(r.hi) || return Double64(p, 0.0)
    delta = r.hi / b.hi + r.lo / b.hi
    return _renorm(p, delta)
end

# ── Comparação / predicados ─────────────────────────────────────────────────
function Base.:(==)(a::Double64, b::Double64)
    (isnan(a.hi) || isnan(b.hi)) && return false
    return a.hi == b.hi && a.lo == b.lo
end

function Base.isless(a::Double64, b::Double64)
    isnan(a.hi) && return !isnan(b.hi)      # NaN < tudo exceto NaN
    isnan(b.hi) && return false
    a.hi < b.hi && return true
    a.hi > b.hi && return false
    return a.lo < b.lo                      # desempate no termo baixo
end

# Comparadores explícitos (o fallback do Base exige promoção e não
# resolve NaN do jeito IEEE); `>=`/`<=` dão false com NaN por construção.
Base.:<(a::Double64, b::Double64) = isless(a, b)
Base.:>(a::Double64, b::Double64) = isless(b, a)
Base.:<=(a::Double64, b::Double64) = isless(a, b) || a == b
Base.:>=(a::Double64, b::Double64) = a == b || isless(b, a)

Base.isfinite(x::Double64) = isfinite(x.hi)
Base.isnan(x::Double64) = isnan(x.hi)
Base.isinf(x::Double64) = isinf(x.hi)
Base.iszero(x::Double64) = iszero(x.hi) && iszero(x.lo)
Base.sign(x::Double64) = Double64(sign(x.hi), 0.0)
function Base.abs(x::Double64)
    x.hi == 0.0 && return Double64(0.0, abs(x.lo))   # ±0.0 (e lo também)
    return x.hi < 0 ? Double64(-x.hi, -x.lo) : x
end
Base.copysign(x::Double64, y::Double64) = x.hi < 0 ? (y.hi < 0 ? x : -x) : (y.hi < 0 ? -x : x)

# ── Conversões ──────────────────────────────────────────────────────────────
Base.Float64(x::Double64) = x.hi + x.lo            # arredondamento único (soma exata)
Base.Float32(x::Double64) = Float32(Float64(x))
Base.convert(::Type{Float64}, x::Double64) = x.hi + x.lo
Base.convert(::Type{Double64}, x::Double64) = x
Base.convert(::Type{Double64}, x::Float64) = Double64(x, 0.0)
Base.convert(::Type{Double64}, x::Integer) = Double64(Float64(x), 0.0)
Base.convert(::Type{Double64}, x::AbstractFloat) = Double64(Float64(x), 0.0)

"""Conversão exata BigFloat → dd: hi = arredondamento, resto = resíduo."""
function Base.convert(::Type{Double64}, x::BigFloat)
    hi = Float64(x)
    rest = setprecision(BigFloat, 256) do
        x - big(hi)
    end
    return Double64(hi, Float64(rest))
end

"""dd → BigFloat (soma hi+lo é exata em qualquer precisão ≥ 107 bits)."""
function Base.convert(::Type{BigFloat}, x::Double64)
    return setprecision(BigFloat, 256) do
        big(x.hi) + big(x.lo)
    end
end
Base.big(x::Double64) = convert(BigFloat, x)

Double64(x::Double64) = x
Double64(x::Real) = Double64(Float64(x), 0.0)

# ── Promoção ────────────────────────────────────────────────────────────────
# Float64 → Double64 é EXATO (lo = 0), então dd ganha: aritmética mista
# acontece em dd sem perda. BigFloat ganha para preservar validação.
Base.promote_rule(::Type{Double64}, ::Type{Float64}) = Double64
Base.promote_rule(::Type{Double64}, ::Type{BigFloat}) = BigFloat
Base.promote_rule(::Type{Double64}, ::Type{Float32}) = Double64
Base.promote_rule(::Type{Double64}, ::Type{<:Integer}) = Double64

# min/max/signbit do Base usam `x < 0` (Int) — evita o caminho de promoção
Base.signbit(x::Double64) = signbit(x.hi)

# ── Aritmética mista (via promoção) ─────────────────────────────────────────
Base.:+(a::Double64, b::Real) = a + convert(Double64, b)
Base.:+(a::Real, b::Double64) = convert(Double64, a) + b
Base.:-(a::Double64, b::Real) = a - convert(Double64, b)
Base.:-(a::Real, b::Double64) = convert(Double64, a) - b
Base.:*(a::Double64, b::Real) = a * convert(Double64, b)
Base.:*(a::Real, b::Double64) = convert(Double64, a) * b
Base.:/(a::Double64, b::Real) = a / convert(Double64, b)
Base.:/(a::Real, b::Double64) = convert(Double64, a) / b

# ── Necessidades de AbstractFloat ───────────────────────────────────────────
Base.zero(::Type{Double64}) = Double64(0.0, 0.0)
Base.one(::Type{Double64}) = Double64(1.0, 0.0)
Base.eps(::Type{Double64}) = Double64(eps(Float64), 0.0)   # piso: eps do hi
Base.eps(x::Double64) = Double64(eps(x.hi), 0.0)
Base.floatmin(::Type{Double64}) = Double64(floatmin(Float64), 0.0)
Base.floatmax(::Type{Double64}) = Double64(floatmax(Float64), 0.0)
Base.typemin(::Type{Double64}) = Double64(-floatmax(Float64), 0.0)
Base.typemax(::Type{Double64}) = Double64(floatmax(Float64), 0.0)
Base.widen(::Type{Double64}) = BigFloat

function Base.show(io::IO, x::Double64)
    if iszero(x.lo)
        print(io, "Double64(", x.hi, ")")
    else
        print(io, "Double64(", x.hi, ", lo=", x.lo, ")")
    end
end
Base.show(io::IO, ::MIME"text/plain", x::Double64) = show(io, x)

end # module
