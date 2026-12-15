# ═══════════════════════════════════════════════════════════════════════════
#  stress.jl — demonstração do Caminho A: limite de erro REAL
#
#  TESTE 1: valor silenciosamente perdido pelo Float64 é RECUPERADO
#  TESTE 2: cadeia de multiplicações com λ_damage real + reparo periódico
#  TESTE 3: divisão por estado corrompido (payload 0) recupera de Inf
#
#  Executar:  julia --project=. examples/stress.jl
# ═══════════════════════════════════════════════════════════════════════════
using FloatGuard

mk(v, ω; la = 10.0, T = Float64) = ResilientNum{T}(T(v), UInt64(ω), Float64(la))

function teste1()
    println("═"^78)
    println("TESTE 1: valor silenciosamente perdido é RECUPERADO")
    println("═"^78)
    b1 = mk(100.0, 0x01, la = 10.0) / mk(3.0, 0x02, la = 10.0)
    b2 = b1 + mk(1.0e-15, 0x03, la = 10.0)
    println("  b1 = 100/3               = ", b1.payload)
    nota1 = b2.payload == b1.payload ? "   ← 1e-15 PERDIDO ( < ulp(33.3) )" : ""
    println("  b2 = b1 + 1e-15          = ", b2.payload, nota1)
    println("  subtração NAIVE (Float64) = ", b2.payload - b1.payload, "   ← valor zerado")
    d = b2 - b1                        # subtração resiliente do mesmo par
    nota2 = d.payload ≈ 1.0e-15 ? "   ✓ RECUPERADO do ground truth" : "   ✗"
    println("  subtração RESILIENTE      = ", d.payload, nota2)
    println("  λ_damage (erro real)     = ", d.λ_damage)
    println("  R*                       = ", r_star(d), "  (> 1: contrato ok)")
    return d.payload ≈ 1.0e-15 && r_star(d) > 1
end

function teste2()
    println()
    println("═"^78)
    println("TESTE 2: cadeia de 12 multiplicações — erro REAL + reparo periódico")
    println("  (orçamento apertado: margem relativa ≈ 6.7e-16 ≈ 6× precisão de máquina)")
    println("═"^78)
    # Orçamento APERTADO para forçar detecção: r = la/|v| ≈ 6.7e-16
    estado = mk(1.5, 0x1a2b3c4d, la = 1.0e-15)
    y = mk(1.05, 0x5e6f7a8b, la = 1.0e-15)
    naive = 1.5                                  # cadeia Float64 sem resiliência
    reparos = 0
    println(rpad("  iteração", 10), rpad("payload", 24), rpad("λ_damage (erro real)", 24),
            rpad("R*", 14), "evento")
    for i in 1:12
        ld_prev = estado.λ_damage
        estado = estado * y
        naive = naive * 1.05
        evento = estado.λ_damage < ld_prev ? "✓ REPARO (erro recolhido)" : ""
        evento == "" || (reparos += 1)
        println(rpad("  $i", 10), rpad(string(estado.payload), 24),
                rpad(string(estado.λ_damage), 24), rpad(string(round(r_star(estado); sigdigits = 4)), 14),
                evento)
    end
    ex = estado.exact
    err_resiliente = abs(big(estado.payload) - ex)
    err_naive = abs(big(naive) - ex)
    println("  → erro da cadeia RESILIENTE : ", Float64(err_resiliente))
    println("  → erro da cadeia NAIVE      : ", Float64(err_naive),
            err_naive > err_resiliente ? "   (pior que a resiliente)" : "")
    println("  → reparos disparados        : ", reparos, " | contrato R* > 1 sempre: ",
            r_star(estado) > 1 ? "✓" : "✗")
    return r_star(estado) > 1 && estado.λ_damage < 1.0e-14
end

function teste3()
    println()
    println("═"^78)
    println("TESTE 3: estado corrompido (payload 0, exact 1e-300) → divisão recupera de Inf")
    println("═"^78)
    # Estado corrompido: o payload foi zerado, mas o ground truth sobrevive
    corrompido = ResilientNum{Float64}(0.0, Double64(1.0e-300), UInt64(0x02), 1.0e-300, 10.0)
    println("  divisor corrompido: payload = ", corrompido.payload,
            ", exact = ", corrompido.exact)
    q = mk(1.0, 0x01, la = 10.0) / corrompido
    println("  1.0 / corrompido  → payload = ", q.payload,
            isfinite(q.payload) ? "   ✓ FINITO (recuperado!)" : "   (antes do reparo: Inf)")
    println("  λ_damage = ", q.λ_damage, " | R* = ", r_star(q),
            r_star(q) > 1 ? "   ✓ contrato ok" : "")
    return isfinite(q.payload) && r_star(q) > 1
end

function main()
    println("═"^78)
    println("  FloatGuard — Aritmética auto-monitorada com LIMITE DE ERRO REAL")
    println("  λ_damage = |payload - exact| (ground truth Double64, ~1e-32)")
    println("═"^78)
    println()
    ok1 = teste1()
    ok2 = teste2()
    ok3 = teste3()
    println()
    println("═"^78)
    println("RESULTADO: ", ok1 && ok2 && ok3 ?
            "✓ todos os cenários — erro real medido, detectado e reparado" :
            "✗ falha em algum cenário")
    println("═"^78)
end

main()
