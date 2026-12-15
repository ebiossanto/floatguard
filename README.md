# FloatGuard — Aritmética auto-monitorada com limite de erro real

**O que é:** uma biblioteca Julia de protótipo (artefato de pesquisa/portfólio) em que
cada número carrega, junto do payload, o **erro absoluto real** `λ_damage` medido contra
um ground truth em alta precisão — `Double64` (double-double, ~32 dígitos) por padrão,
`BigFloat` (256 bits) como backend de validação — e um orçamento `λ_adapt`,
monitorando o índice

```
R* = λ_adapt / λ_damage     estável  ⟺  R* > 1
```

Quando `R* ≤ 1` (tipping point), a mitigação **recalcula o payload a partir do ground
truth** (`T(exact)`): o erro cai para o arredondamento final e `R*` é restaurado —
nunca piora.

**O que NÃO é (honestidade primeiro):**
- **Não é uma linguagem** — é um tipo sobrecarregado em Julia (`ResilientNum`), sem
  parser, sintaxe ou compilador próprios.
- **Não é de segurança** — não há modelo de ameaça/atacante; protege contra **perda de
  precisão numérica**, que é *confiabilidade*, não segurança.
- **Não é competitivo contra `BigFloat` puro** em precisão final — o valor do
  mecanismo é **diagnóstico**: detectar e recuperar valor silenciosamente perdido em
  código existente.

## O problema que ataca

```julia
x = 100/3 + 1e-15        # o 1e-15 some silenciosamente no Float64
x == 100/3               # true — valor perdido, sem nenhum aviso
```

O FloatGuard mede `λ_damage = |payload − exact|` em cada operação e **recupera** o
valor perdido quando o orçamento estoura.

Para código legado existe o **modo diagnóstico** (`src/diagnostics.jl`):

```julia
y = @fg_monitor begin      # reescreve + - * / no AST, sem mudar o código
    x = 100/3
    x + 1e-15              # ← "1 valor perdido silenciosamente"
end
fg_report()                # relatório: perdas, mitigações, R* ≤ 1
```

## Estrutura

```
Linguagem Segura/
├── FloatGuard.md           ← documento do modelo (formalismo, RTL, testbench)
├── ROADMAP.md              ← estado atual + próximos passos de desenvolvimento
├── Project.toml            ← pacote Julia FloatGuard
├── src/FloatGuard.jl       ← tipo ResilientNum{T,E} + operadores + mitigação
├── src/double64.jl         ← backend Double64 (double-double, ground truth padrão)
├── src/diagnostics.jl      ← modo diagnóstico: @fg_monitor + fg_report
├── test/runtests.jl        ← suíte de testes (15.122 asserções)
├── examples/stress.jl      ← 3 cenários: recuperação de valor perdido, cadeia
│                              com reparo periódico, estado corrompido
├── examples/bench.jl       ← benchmark Float64 vs Double64 vs BigFloat
├── examples/diagnostics.jl ← demo do modo diagnóstico em código legado
├── hw/resilient_r_star_block.v  ← RTL do bloco RPU (10 bits, saturação, ψ(ω))
├── hw/resilient_r_star_tb.v     ← testbench (injeção de erro → trigger → recuperação)
└── README.md
```

## Toolchain

| Ferramenta | Status |
|---|---|
| Julia 1.10.2 (`D:\Biblioteca\Desktop-Pessoal\Julia\julia-1.10.2`) | ✅ instalada |
| Icarus Verilog 13.0 (`%LOCALAPPDATA%\Temp\opencode\msys64\ucrt64\bin`) | ✅ instalado (MSYS2 portátil) |
| Chocolatey 2.7.5 | ⚠ presente, mas sem elevação (instalação manual de pacotes falha) |

## Como executar

```powershell
# suíte de testes
julia --project=. test\runtests.jl

# cenários de demonstração (saída em tela)
julia --project=. examples\stress.jl

# benchmark: Float64 puro vs Double64 (default) vs BigFloat
julia --project=. examples\bench.jl

# modo diagnóstico: detecta perda silenciosa em código legado
julia --project=. examples\diagnostics.jl

# simulação RTL (iverilog 13.0 — MSYS2 portátil)
$iv = "$env:LOCALAPPDATA\Temp\opencode\msys64\ucrt64\bin"
& "$iv\iverilog.exe" -o rstar.out hw\resilient_r_star_block.v hw\resilient_r_star_tb.v
& "$iv\vvp.exe" rstar.out
```

## Tabela de evidências

Cada afirmação ↔ teste que a comprova (execução real, 100% verde — 15.122 asserções):

| # | Afirmação | Evidência |
|---|---|---|
| 1 | `R* = λ_adapt/λ_damage` é o índice de estabilidade | testset *"R* e construção base"* |
| 2 | `λ_damage` é o **erro absoluto real** `|payload − exact|` | testset *"λ_damage = \|payload - exact\| (erro real)"* — 15 asserções contra o ground truth |
| 3 | Orçamento `λ_adapt` é **relativo**: margem `r = λ_adapt/\|exact\|` nunca degrada (`min()`) | `check_contract(r_min=…)` em soma, subtração, divisão, multiplicação e Float32 |
| 4 | Cancelamento catastrófico é capturado (erro absoluto real do resultado pequeno) | testset *"cancelamento catastrófico"* |
| 5 | Divisão sobrevive a singularidade (`v_B≈0`) e por zero recupera de `Inf` | testset *"divisão por magnitude decrescente e por zero"* |
| 6 | **Lema 1:** `R*` nunca diverge (mitigação restaura o contrato) | testset *"propriedade global"* — 2000 operações aleatórias com seed fixa |
| 7 | Mitigação **nunca piora**: só aplica se `λ_damage` novo ≤ antigo | testset *"mitigação reduz erro e melhora payload"* |
| 8 | Valor silenciosamente perdido pelo Float64 é **recuperado** do ground truth | testset *"valor silenciosamente perdido é recuperado"* |
| 9 | ω evolui por XOR (soma), trança (subtração), soma mód 2⁶⁴ (multiplicação) e inverso modular (divisão) | testset *"evolução de ω"* |
| 10 | Funciona em precisão simples (`Float32`) — erro maior detectado e reparado | testset *"operadores em Float32"* |
| 11 | Modelo bate com cálculo **independente** em `BigFloat` | testset *"ground truth bate com cálculo independente"* |
| 12 | Cadeia de 12 multiplicações: 6 reparos, contrato `R*>1` sempre | `examples/stress.jl` → TESTE 2 |
| 13 | RTL Verilog (comparador sem divisor, saturação, `ψ(ω)` por shift) | ✅ **simulado com iverilog 13.0** — ver log abaixo |
| 14 | Backends `Double64` (default) e `BigFloat` (validação) **dão o mesmo resultado** | testset *"backends: Double64 e BigFloat concordam"* (rtol 1e-30) |
| 15 | `Double64` é ~22× mais rápido que `BigFloat` para o mesmo `λ_damage` real | `examples/bench.jl` — 200k ops: 0,2 ms (Float64) / 21 ms (dd) / 469 ms (BigFloat) |
| 16 | **Modo diagnóstico:** `@fg_monitor` detecta valor silenciosamente perdido (`x + ε == x`) em código legado sem alterá-lo | testsets *"modo diagnóstico"* (16 asserções) + `examples/diagnostics.jl` |
| 17 | O monitor observa mitigações (payload corrigido vs naive) e não falsa violação de `R* ≤ 1` | testset *"modo diagnóstico: mitigação e ResilientNum observados"* |

### Log da simulação RTL (iverilog 13.0)

```
dano acumula:    λ_damage 16→18→25→35→197   (erros 5, 8, 160 — R* > 1, sem gatilho)
estresse:        197 + 80 + 2 = 279 > 256   →  ☠ TRIGGER R* ≤ 1  (t=65 ns)
mitigação ψ(ω):  279 >> 2 = 69              →  λ_damage recolhido (ω=0xABC, bits[1:0]=00)
recuperação:     69 + 1 + 2 = 72 < 256      →  trigger limpa, estado estável (t=75 ns)
[SIM] Concluida com sucesso.
```

## Correções sobre o documento original

1. **Layout 64 bits** — mapa de registradores do RTL coincide com a Seção 1
   (inclui `ORIGIN_REG[43:32]`, campos de 10 bits, saturação em 1023).
2. **Métrica descartada** — Landauer/`Φ`/`E_canc`/`ψ_max` e as constantes
   `k_B`, `K_NORM`, `α`, `γ` saíram do código; `λ_damage` é agora o erro
   absoluto real contra ground truth em alta precisão (Caminho A).
3. **Prova reescrita** — Lema 1 (sob margem factível `r_min > u`, a mitigação
   sempre dispara e restaura `R* ≥ r_min/u`) + Teorema de invariância
   (`R* > 1` é preservado por indução); validação empírica com 2000
   operações aleatórias no testset *"propriedade global"*.
4. **Caminho A** — `λ_damage` deixou de ser contador de entropia fictícia e passou
   a ser o erro absoluto real contra ground truth em alta precisão (`Double64`
   por padrão, `BigFloat` 256 bits para validação); a
   mitigação recalcula o payload (`T(exact)`) em vez de contrair um número
   inventado.
5. **Orçamento relativo** — `λ_adapt` absoluto seria factível apenas para
   `|x| < λ_adapt/u` (impossível em cadeias que crescem); agora herda a margem
   relativa `min()` dos operandos e aplica-a à magnitude do resultado.
6. **PoC Python** — `precision_loss` era tautologia (sempre `0.1`); agora emula
   arredondamento float32 via `struct` e mede o erro real contra `float` double
   (ground truth), com mitigação por recálculo — validado em execução.
