# ═══════════════════════════════════════════════════════════════════════════
#  bench.jl — benchmark dos 3 modos de trabalho do FloatGuard
#
#    1. Float64 puro          → referência (sem monitoramento)
#    2. FloatGuard + Double64 → λ_damage REAL com custo ~5-10× Float64
#    3. FloatGuard + BigFloat → λ_damage REAL com custo MPFR (~100×)
#
#  Executar:  julia --project=. examples/bench.jl
# ═══════════════════════════════════════════════════════════════════════════
using FloatGuard

const N = 200_000

mk(v, ω; la = 10.0, T = Float64, E = FloatGuard.DEFAULT_BACKEND) =
    ResilientNum{T,E}(T(v), UInt64(ω), Float64(la))

"""Cadeia de N somas/multiplicações alternadas. Devolve o payload final."""
function chain(::Type{T}, ::Type{E}, n) where {T,E}
    acc = ResilientNum{T,E}(T(1.0), UInt64(0x01), 10.0)
    x = ResilientNum{T,E}(T(1.0000001), UInt64(0x02), 10.0)
    for i in 1:n
        acc = iseven(i) ? acc * x : acc + x
    end
    return acc.payload
end

function chain_naive(n)
    acc = 1.0
    x = 1.0000001
    for i in 1:n
        acc = iseven(i) ? acc * x : acc + x
    end
    return acc
end

function medir(f, args...)
    f(args...)                    # aquecimento (compilação)
    t = @elapsed for _ in 1:3
        f(args...)
    end
    return t / 3
end

function main()
    println("═"^74)
    println("  FloatGuard benchmark — $N operações por cadeia (média de 3)")
    println("═"^74)

    t_naive = medir(chain_naive, N)
    t_dd = medir(chain, Float64, FloatGuard.Double64, N)
    t_bf = medir(chain, Float64, BigFloat, N)

    # sanidade: todos os modos produzem o mesmo payload final
    r_naive = chain_naive(N)
    r_dd = chain(Float64, FloatGuard.Double64, N)
    r_bf = chain(Float64, BigFloat, N)
    @assert r_dd == r_naive == r_bf "payloads divergem: $r_dd / $r_naive / $r_bf"

    println(rpad("  modo", 38), rpad("tempo", 14), "vs Float64 puro")
    println("  " * "─"^70)
    println(rpad("  Float64 puro (sem monitoramento)", 38),
            rpad(string(round(t_naive * 1000; digits = 1)) * " ms", 14), "1.0×")
    println(rpad("  FloatGuard + Double64 (default)", 38),
            rpad(string(round(t_dd * 1000; digits = 1)) * " ms", 14),
            string(round(t_dd / t_naive; digits = 1)) * "×")
    println(rpad("  FloatGuard + BigFloat (validação)", 38),
            rpad(string(round(t_bf * 1000; digits = 1)) * " ms", 14),
            string(round(t_bf / t_naive; digits = 1)) * "×")
    println()
    println("  → Double64 é ", string(round(t_bf / t_dd; digits = 1)),
            "× mais rápido que BigFloat para o MESMO λ_damage real")
    println("  → payloads idênticos nos 3 modos: ✓")
    println("═"^74)
end

main()
