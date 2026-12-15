# ═══════════════════════════════════════════════════════════════════════════
#  Testes — FloatGuard (limite de erro REAL)
#  Verifica: λ_damage = |payload - exact|, crescimento em cadeias,
#  mitigação que reduz erro de verdade, contrato R* > 1.
# ═══════════════════════════════════════════════════════════════════════════
using Test
using Random
using FloatGuard

const RA = FloatGuard

"Construtor conveniente: entrada exata (λ_damage = 0)."
mk(v, ω; la = 10.0, T = Float64) =
    ResilientNum{T}(T(v), UInt64(ω), Float64(la))

"Contrato: orçamento sempre positivo, R* > 1 quando há erro, e factível
(orçamento cobre o melhor Float64 possível, u·|exact|). `r_min` opcional
verifica a invariância da margem relativa λ_adapt/|exact|."
function check_contract(n::ResilientNum; r_min::Union{Nothing,Real}=nothing)
    @test n.λ_damage >= 0
    @test n.λ_adapt >= RA.BUDGET_FLOOR       # orçamento sempre positivo
    if isfinite(n.λ_damage) && n.λ_damage > 0
        @test r_star(n) > 1                  # contrato central pós-mitigação
    end
    if isfinite(n.exact)
        @test isfinite(n.payload)            # payload só é Inf se exact for
        u = eps(typeof(n.payload)) / 2
        @test n.λ_adapt > u * abs(n.exact) * 0.999   # factível: r > u
        if r_min !== nothing                 # margem relativa não degrada
            @test n.λ_adapt / abs(n.exact) >= r_min * (1 - 1e-9)
        end
    end
end

"λ_damage é exatamente o erro absoluto contra o ground truth."
check_real_error(n::ResilientNum) =
    @test n.λ_damage ≈ _recomputed(n) rtol = 1e-12

_recomputed(n::ResilientNum) =
    (isfinite(n.payload) && isfinite(n.exact)) ?
    Float64(abs(big(n.payload) - n.exact)) : n.λ_damage

# ── 1. Fundamentos ──────────────────────────────────────────────────────────
@testset "R* e construção base" begin
    x = mk(1.5, 0x1a2b3c4d, la = 10.0)
    @test r_star(x) == Inf              # entrada exata: erro zero
    @test x.origin_track == UInt64(0x1a2b3c4d)
    @test x isa Number
    @test x.λ_damage == 0.0
    @test x.exact == big(1.5)
    check_real_error(x)
end

# ── 2. λ_damage é erro absoluto REAL ────────────────────────────────────────
@testset "λ_damage = |payload - exact| (erro real)" begin
    # ground truth confere com BigFloat manual
    a = mk(0.1, 0x01)
    b = mk(0.2, 0x02)
    c = a + b
    @test c.exact ≈ big(0.1) + big(0.2) rtol = 1e-30
    check_real_error(c)
    @test c.λ_damage < 1e-15            # erro de arredondamento Float64

    # erro medido bate com cálculo independente
    x = mk(1.0000001, 0x03)
    y = mk(1.0000000, 0x04)
    z = x - y
    @test z.λ_damage ≈ abs(big(z.payload) - (big(1.0000001) - big(1.0000000))) rtol = 1e-12
    check_real_error(z)

    # valores de partida diferentes: erro inicial é zero em todos
    for v in (0.1, 1/3, 1e-8, 1e8, floatmax(Float64)/2)
        n = mk(v, 0x00, la = 10.0)
        @test n.λ_damage == 0.0
        @test n.exact == big(Float64(v))
    end
end

# ── 3. Soma encadeada mantém o contrato ─────────────────────────────────────
@testset "soma encadeada mantém o contrato" begin
    acc = mk(0.0, 0x1111, la = 100.0)
    r0 = 100.0 / 0.5                    # margem relativa pós-1ª soma: 200
    for i in 1:200
        acc = acc + mk(0.5, 0x2222, la = 100.0)
        check_contract(acc; r_min = r0)
        check_real_error(acc)
    end
    @test acc.payload ≈ 100.0 atol = 1e-9
end

# ── 4. Subtração: cancelamento catastrófico ─────────────────────────────────
@testset "cancelamento catastrófico" begin
    a = mk(1.0000001, 0xfafb, la = 15.0)
    b = mk(1.0000000, 0xfcfd, la = 15.0)
    r0 = 15.0 / 1.0000001               # margem relativa dos operandos
    s = a - b
    @test s.payload ≈ 1.0e-7 atol = 1e-14
    check_contract(s; r_min = r0)       # orçamento 15·1e-7 (relativo!), não 15
    check_real_error(s)
    # subtração de iguais: payload exatamente 0, sem NaN/Inf
    z = a - mk(1.0000001, 0x0001, la = 15.0)
    @test z.payload == 0.0
    @test z.λ_damage == 0.0             # 0 - 0 é exato em Float64
    check_contract(z; r_min = r0)
end

# ── 5. Divisão ──────────────────────────────────────────────────────────────
@testset "divisão por magnitude decrescente e por zero" begin
    a = mk(1.0000001, 0xfafb, la = 15.0)
    d = mk(0.01, 0xfefe, la = 15.0)
    r0 = 15.0 / 1.0000001
    loop = a
    for i in 1:4
        loop = loop / d
        check_contract(loop; r_min = r0)
        check_real_error(loop)
    end
    @test loop.payload ≈ 1.0000001e8 rtol = 1e-6

    # divisão por zero com exact = 0: resultado Inf consistente (erro 0)
    z = a / mk(0.0, 0x0002, la = 15.0)
    @test isinf(z.payload) && isinf(z.exact)
    @test z.λ_damage == 0.0
    check_contract(z)

    # denominador negativo próximo de zero preserva o sinal
    zn = a / mk(-1e-18, 0x0003, la = 15.0)
    @test zn.payload < 0 && isfinite(zn.payload)
    check_contract(zn; r_min = r0)
    check_real_error(zn)
end

# ── 6. Cadeia de multiplicações (12 iterações) ──────────────────────────────
@testset "loop de multiplicação nunca colapsa" begin
    estado = mk(1.5, 0x1a2b3c4d, la = 10.0)
    y = mk(1.05, 0x5e6f7a8b, la = 10.0)
    r0 = 10.0 / 1.5                     # margem relativa inicial
    for i in 1:12
        estado = estado * y
        check_contract(estado; r_min = r0)
        check_real_error(estado)
    end
    @test estado.payload ≈ 1.5 * 1.05^12 rtol = 1e-12
    @test estado.λ_damage < 10.0
end

# ── 7. Propriedade aleatória (2000 operações, seed fixa) ────────────────────
@testset "propriedade global: R* nunca diverge" begin
    rng = MersenneTwister(20261210)
    ops = (+, -, *, /)
    pool = [mk(0.1 + 10rand(rng), rand(rng, UInt64);
               la = 5 + 95rand(rng)) for _ in 1:8]
    la_min = minimum(p.λ_adapt for p in pool)
    r_min = minimum(p.λ_adapt / abs(p.exact) for p in pool)  # margem relativa
    n_ops = 0
    attempts = 0
    while n_ops < 2000 && attempts < 40_000
        attempts += 1
        A = pool[rand(rng, 1:8)]
        B = pool[rand(rng, 1:8)]
        f = ops[rand(rng, 1:4)]
        # Overflow IEEE 754 fora do contrato: recria variável PRESERVANDO a
        # margem relativa mínima (la ≥ r_min·|v| mantém o invariante r ≥ r_min)
        if !isfinite(f(A.payload, B.payload))
            v_new = 0.1 + 10rand(rng)
            la_new = max(la_min + (100 - la_min) * rand(rng), r_min * v_new)
            pool[rand(rng, 1:8)] = mk(v_new, rand(rng, UInt64); la = la_new)
            continue
        end
        C = try
            f(A, B)
        catch e
            @test e isa DomainError
            continue
        end
        n_ops += 1
        check_contract(C; r_min = r_min)
        check_real_error(C)
        pool[rand(rng, 1:8)] = C
    end
    @test n_ops == 2000
end

# ── 8. Mitigação: reduz erro REAL e melhora payload ─────────────────────────
@testset "mitigação reduz erro e melhora payload" begin
    # Estado com erro alto: payload distante do ground truth
    v = 1.0
    ex = setprecision(BigFloat, 256) do
        big(1.0) + big(1e-10)
    end
    n = ResilientNum{Float64}(v, ex, UInt64(0x00), 1e-10, 1e-11)
    @test r_star(n) < 1                  # gatilho armado

    n_mit = mitigar_colapso(n)
    # payload melhorou: agora é a melhor aproximação de exact
    @test n_mit.payload == Float64(n_mit.exact)
    @test n_mit.payload != v            # mudou de fato
    # erro reduziu dramaticamente (acumulado → só arredondamento final)
    @test n_mit.λ_damage < n.λ_damage
    @test n_mit.λ_damage < 1e-15
    # contrato restaurado
    @test r_star(n_mit) > 1
    check_real_error(n_mit)

    # pior caso: exact = Inf → não dá para melhorar, retorna inalterado
    n_inf = ResilientNum{Float64}(1.0, BigFloat(Inf), UInt64(0x00), Inf, 10.0)
    @test mitigar_colapso(n_inf) === n_inf

    # nunca piora: se T(exact) não reduz o erro, mantém o estado
    n_ok = mk(1.0, 0x00, la = 10.0)
    @test r_star(n_ok) == Inf            # erro zero, gatilho nunca dispara
    @test mitigar_colapso(n_ok).λ_damage == 0.0

    # recuperação de divisão por zero: payload Inf mas exact finito
    # (caso em que B.payload == 0 mas B.exact ≠ 0 — impossível aqui pois
    #  construtor exato garante exact == T(payload); testado via 5-arg,
    #  com estado corrompido no backend padrão Double64)
    b_edge = ResilientNum{Float64}(0.0, Double64(1e-300), UInt64(0x02), 1e-300, 10.0)
    q = mk(1.0, 0x01, la = 10.0) / b_edge
    # payload = Inf (divisão por 0.0), exact = 1/1e-300 = 1e300 finito
    if isinf(q.payload) && isfinite(q.exact)
        q_mit = mitigar_colapso(q)
        @test isfinite(q_mit.payload)   # recuperado!
        @test q_mit.λ_damage < q.λ_damage
    end
end

# ── 9. Recuperação de valor perdido por cancelamento ────────────────────────
@testset "valor silenciosamente perdido é recuperado" begin
    # Cenário clássico: 1e-15 é menor que ulp(33.33) ≈ 7.1e-15, então o
    # Float64 o descarta na soma — e a subtração seguinte retornaria 0.
    b1 = mk(100.0, 0x01, la = 10.0) / mk(3.0, 0x02, la = 10.0)
    b2 = b1 + mk(1.0e-15, 0x03, la = 10.0)
    @test b2.payload == b1.payload             # confirmado: 1e-15 perdido
    @test (b2.payload - b1.payload) == 0.0     # subtração NAIVE daria 0

    # Estado bruto (sem mitigação): erro real 1e-15 vs orçamento 1e-16
    raw = ResilientNum{Float64}(0.0, big(1.0e-15), UInt64(0x04), 1e-15, 1e-16)
    @test r_star(raw) < 1                      # gatilho armado (R* = 0.1)

    # Versão resiliente: o operador detecta e restaura do ground truth
    d = b2 - b1
    @test d.payload ≈ 1.0e-15 rtol = 1e-12     # VALOR RECUPERADO (não 0)
    @test r_star(d) > 1                        # contrato restaurado
    @test d.λ_damage < 1.0e-15                 # erro real zerado/reduzido
    check_real_error(d)
    # mitigação direta no estado bruto produz o mesmo resultado
    d_fix = mitigar_colapso(raw)
    @test d_fix.payload ≈ 1.0e-15 rtol = 1e-12
    @test r_star(d_fix) > 1
end

# ── 10. Float32 ─────────────────────────────────────────────────────────────
@testset "operadores em Float32" begin
    a = mk(1.5f0, 0x11, la = 10.0, T = Float32)
    b = mk(1.05f0, 0x22, la = 10.0, T = Float32)
    r0 = 10.0 / 1.5
    for C in (a + b, a - b, a * b, a / b)
        @test C isa ResilientNum{Float32}
        check_contract(C; r_min = r0)
        check_real_error(C)
    end
    # Float32 tem erro maior (u = 2⁻²⁴): 0.1+0.2 perde dígitos nas duas
    # precisões, mas ~7 ordens de grandeza mais em Float32
    c32 = mk(0.1f0, 0x11, la = 10.0, T = Float32) +
           mk(0.2f0, 0x22, la = 10.0, T = Float32)
    c64 = mk(0.1, 0x11, la = 10.0) + mk(0.2, 0x22, la = 10.0)
    @test c32.λ_damage > 1.0f-9            # erro Float32 visível (~7.5e-9)
    @test c64.λ_damage < 1.0f-15           # erro Float64 muito menor
    @test c32.λ_damage > c64.λ_damage
end

# ── 10. ω evolui deterministicamente ────────────────────────────────────────
@testset "evolução de ω (XOR / soma / trança / modular)" begin
    a = mk(2.0, 0xff00ff00ff00ff00, la = 10.0)
    b = mk(3.0, 0x00ff00ff00ff00ff, la = 10.0)
    @test (a + b).origin_track == 0xff00ff00ff00ff00 ⊻ 0x00ff00ff00ff00ff
    @test (a - b).origin_track == 0xff00ff00ff00ff00 ⊻ ~UInt64(0x00ff00ff00ff00ff)
    @test (a * b).origin_track == UInt64(0xff00ff00ff00ff00 + 0x00ff00ff00ff00ff)
    q = a / b
    ω_B = big(0x00ff00ff00ff00ff | 0x01)
    esperado = UInt64(mod(big(0xff00ff00ff00ff00) * invmod(ω_B, big(2)^64), big(2)^64))
    @test q.origin_track == esperado
end

# ── 11. Verificação independente contra BigFloat manual ─────────────────────
@testset "ground truth bate com cálculo independente" begin
    # ground truth: soma exata dos MESMOS Float64 de entrada (não dos racionais)
    a = mk(1.0 / 3.0, 0x01, la = 10.0)
    b = mk(1.0 / 7.0, 0x02, la = 10.0)
    c = a + b
    independente = big(1.0 / 3.0) + big(1.0 / 7.0)
    @test c.exact ≈ independente rtol = 1e-30
    @test c.λ_damage ≈ abs(big(c.payload) - independente) rtol = 1e-12

    # produto de cadeia: compara com BigFloat iterado
    p = mk(1.1, 0x03, la = 10.0)
    ref = big(1.1)
    for i in 1:6
        p = p * mk(1.1, 0x04, la = 10.0)
        ref = ref * big(1.1)
    end
    @test p.exact ≈ ref rtol = 1e-30
    @test p.λ_damage ≈ abs(big(p.payload) - ref) rtol = 1e-12
end

# ── 12. Backends: Double64 (default) vs BigFloat (validação) ────────────────
@testset "backends: Double64 e BigFloat concordam" begin
    # backend padrão é o double-double
    @test mk(1.0, 0x00).exact isa Double64

    # Double64 é EXATO em Float64: ida e volta sem perda
    for x in (0.1, 1 / 3, 1e-300, floatmax(Float64), -2.5)
        @test Double64(x).lo == 0.0
        @test Float64(Double64(x)) == x
    end

    # mesmo estado nos dois backends → mesmo payload, ω e λ_damage concordante
    vA, vB = 1.0 / 3.0, 1.0 / 7.0
    a_dd = ResilientNum{Float64}(vA, Double64(vA), UInt64(0x01), 0.0, 10.0)
    b_dd = ResilientNum{Float64}(vB, Double64(vB), UInt64(0x02), 0.0, 10.0)
    a_bf = ResilientNum{Float64,BigFloat}(vA, big(vA), UInt64(0x01), 0.0, 10.0)
    b_bf = ResilientNum{Float64,BigFloat}(vB, big(vB), UInt64(0x02), 0.0, 10.0)
    for op in (+, -, *, /)
        r_dd = op(a_dd, b_dd)
        r_bf = op(a_bf, b_bf)
        @test r_dd.payload == r_bf.payload            # mesmo Float64 de saída
        @test r_dd.origin_track == r_bf.origin_track  # ω independente do backend
        @test r_dd.λ_damage ≈ r_bf.λ_damage rtol = 1e-12  # erro medido concorda
        @test r_star(r_dd) > 1 && r_star(r_bf) > 1
    end

    # dd reproduz o BigFloat no arredondamento final que importa
    @test Float64(Double64(0.1) + Double64(0.2)) == Float64(big(0.1) + big(0.2))

    # mitigação nos dois backends → mesmo payload final
    ex = big(1.0) + big(1e-10)
    n_dd = ResilientNum{Float64}(1.0, convert(Double64, ex), UInt64(0x00), 1e-10, 1e-11)
    n_bf = ResilientNum{Float64}(1.0, ex, UInt64(0x00), 1e-10, 1e-11)
    @test mitigar_colapso(n_dd).payload == mitigar_colapso(n_bf).payload
end

# ── 13. Modo diagnóstico (@fg_monitor) ──────────────────────────────────────
@testset "modo diagnóstico: perda silenciosa detectada" begin
    # o código legado se comporta EXATAMENTE como sem monitoramento
    y = @fg_monitor begin
        x = 100 / 3
        x + 1e-15            # x + ε == x → 1e-15 some silenciosamente
    end
    @test y == 100 / 3       # valor idêntico ao IEEE nativo
    c = fg_report(devnull)
    @test c.lost == 1
    @test c.mitigation == 0 && c.rstar == 0
    ev = only(fg_events())
    @test ev.kind === :silent_loss && ev.op === :+

    # código limpo → zero eventos
    z = @fg_monitor begin
        a = 1.5 + 2.5
        a * 3.0
    end
    @test z == 12.0
    c = fg_report(devnull)
    @test c == (lost = 0, mitigation = 0, rstar = 0)

    # += também é instrumentado
    w = @fg_monitor begin
        b = 1.0
        b += 1.0e-16         # some em 1.0 → perda silenciosa
        b
    end
    @test w == 1.0
    @test fg_report(devnull).lost == 1

    # fg_reset / fg_events
    fg_reset()
    @test isempty(fg_events())
    @test fg_report(devnull) == (lost = 0, mitigation = 0, rstar = 0)
end

@testset "modo diagnóstico: mitigação e ResilientNum observados" begin
    # divisor corrompido (payload 0, exact 1e-300): naive = Inf,
    # resiliente recupera finito → evento :mitigation
    corrompido = ResilientNum{Float64}(0.0, Double64(1e-300),
                                       UInt64(0x09), 1e-300, 10.0)
    w = @fg_monitor begin
        1.0 / corrompido
    end
    @test isfinite(w.payload) && w.payload > 0
    c = fg_report(devnull)
    @test c.mitigation == 1
    @test c.rstar == 0

    # operação resiliente comum: retorna ResilientNum e não falsa violação
    r = @fg_monitor begin
        n = ResilientNum{Float64}(1.0000001, UInt64(0x01), 15.0)
        m = ResilientNum{Float64}(1.0, UInt64(0x02), 15.0)
        s = n + m
        s += m
        s
    end
    @test r isa ResilientNum
    @test r_star(r) > 1
    c = fg_report(devnull)
    @test c.rstar == 0
end
