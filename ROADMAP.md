# FloatGuard — Roadmap de desenvolvimento

Estado atual: **v0.2 — backend double-double ativo** (15.106 asserções verdes,
RTL simulado). Este arquivo é o ponto de partida para continuar.

## O que já está pronto

- [x] `ResilientNum{T,E}` com `λ_damage = |payload − exact|` — ground truth
      **`Double64` (double-double, ~32 dígitos) por padrão**, `BigFloat` 256b
      como backend de validação (`E = Double64 | BigFloat`)
- [x] `src/double64.jl`: TwoSum/TwoProd(fma), divisão com refinamento de resíduo,
      conversões e promoção — ~22× mais rápido que `BigFloat` (`examples/bench.jl`)
- [x] Orçamento `λ_adapt` relativo (margem `min()` dos operandos)
- [x] Mitigação `T(exact)` — nunca piora, restaura `R* > 1`
- [x] Prova: Lema 1 + Teorema de invariância (Seção 1 de `FloatGuard.md`)
- [x] Suíte: 15.106 asserções (`test/runtests.jl`), incl. concordância dd ↔ BigFloat
- [x] Demo: 3 cenários (`examples/stress.jl`) + benchmark (`examples/bench.jl`)
- [x] RTL 64-bit simulado com iverilog (`hw/`)

## Próximos passos (por prioridade)

### 1. ~~Backend double-double~~ — ✅ CONCLUÍDO (v0.2)
Ground truth `Double64` é o default; `BigFloat` mantido como validação nos
testes (testset *"backends: Double64 e BigFloat concordam"*).
`λ_damage` real com custo ~21 ms/200k ops (vs 469 ms em BigFloat).

### 2. Modo diagnóstico (o nicho real) — ALTA
Ferramenta para rodar em **código legado** sem mudá-lo:
- `@fg_monitor expr` — envolve expressões existentes e loga quando
  `x + ε == x` (valor silenciosamente perdido) ou `R* ≤ 1`.
- Gerar relatório: "nesta simulação, 3 valores foram perdidos silenciosamente".
- Arquivo: novo `src/diagnostics.jl`.

### 3. Operadores restantes — MÉDIA
- [ ] `^` (potência inteira e racional)
- [ ] `sqrt`, `exp`, `log` (derivar `λ_damage` por limites de erro da função)
- [ ] Comparações e `isapprox` usando `λ_damage` como tolerância
- [ ] Reduções (`sum`, `prod`) com Kahan/compensação acoplada

### 4. Float16 — BAIXA
- [ ] `Float16` (mesma lógica, erro maior — já validado em Float32)

### 5. RTL — MÉDIA
- [ ] Divisão/multiplicação no bloco (hoje só soma/subtração no testbench)
- [ ] Síntese real (Yosys) → área/latência para o paper
- [ ] Testbench com injeção de bit-flip aleatório (fuzz)

### 6. Publicação — BAIXA
- [ ] Comparação empírica vs `BigFloat` puro e `IntervalArithmetic.jl`
      (tabela de custo/benefício — honestidade intelectual)
- [ ] Artigo curto: "monitoramento de erro em tempo de execução para
      detecção de perda silenciosa de precisão"

## Restrições conhecidas (não esquecer)

- **Não é linguagem, não é segurança** — não reenquadrar o projeto para isso.
- `ResilientNum` custa ~4-8× memória do `Float64`; o valor é **diagnóstico**,
  não velocidade.
- ω (ORIGIN_TRACK) é rastro de proveniência, **não** criptografia.
- Defender do Windows já quarantinou o instalador do Icarus — usar o MSYS2
  portátil em `%LOCALAPPDATA%\Temp\opencode\msys64` (pode sumir se Temp limpar;
  reinstalar via MSYS2, não o `.exe` do Icarus).
