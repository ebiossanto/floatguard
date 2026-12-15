# ═══════════════════════════════════════════════════════════════════════════
#  diagnostics.jl — demo do MODO DIAGNÓSTICO (ROADMAP #2)
#
#  Roda em código legado SEM mudá-lo: @fg_monitor reescreve + - * / no AST,
#  mede cada operação contra o ground truth e relata:
#    · valores silenciosamente perdidos   (x + ε == x)
#    · mitigações aplicadas               (payload corrigido vs naive)
#    · violações de contrato R* ≤ 1
#
#  Executar:  julia --project=. examples/diagnostics.jl
# ═══════════════════════════════════════════════════════════════════════════
using FloatGuard

println("═"^74)
println("  FloatGuard — modo diagnóstico em código legado")
println("═"^74)

# ── código legado típico (nada de FloatGuard nele) ──────────────────────────
println("\n── simulação legada 1: soma de pequenos incrementos ──")
resultado = @fg_monitor begin
    total = 100.0
    total += 1e-16        # some silenciosamente
    total += 1e-16        # some de novo
    total + 0.5
end
println("  resultado = ", resultado, "  (esperado 100.5 + 2e-16)")

println("\n── simulação legada 2: cadeia de multiplicações ──")
produto = @fg_monitor begin
    p = 1.0000001
    p = p * 1.0000001
    p = p * 1.0
    p = p + 0.0
end
println("  produto = ", produto)

println("\n── código resiliente sob monitoramento (divisão corrompida) ──")
recuperado = @fg_monitor begin
    divisor = ResilientNum{Float64}(0.0, Double64(1e-300), UInt64(0x09), 1e-300, 10.0)
    1.0 / divisor
end
println("  payload recuperado = ", recuperado.payload)

println("\n" * "═"^74)
println("  fim da demo — use fg_events() para inspecionar programaticamente")
println("═"^74)
