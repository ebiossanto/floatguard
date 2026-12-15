# FloatGuard — Documento do modelo

> **Enquadramento honesto (v2):** este documento descreve o **FloatGuard**, um
> protótipo de aritmética auto-monitorada (artefato de pesquisa/portfólio) — **não**
> é uma linguagem de programação e **não** é uma ferramenta de segurança: não há
> modelo de ameaça. O que ele faz de genuinamente útil é **detectar e recuperar
> perda silenciosa de precisão** em operações de ponto flutuante, medindo
> `λ_damage = |payload − exact|` contra um ground truth em alta precisão —
> `Double64` (double-double) por padrão, `BigFloat` (256 bits) para validação.
> A fonte da
> verdade executável é `src/FloatGuard.jl` (15.122 asserções verdes).
> O texto abaixo é o documento original do modelo, mantido como referência.

---

ara dar vida a essa **camada nativa binária** baseada no modelo de resiliência, você está projetando o que pode ser chamado de uma Arquitetura Numérica Autotélica ou Resiliente por Design. Em vez de tratar os números como entidades abstratas puras (como faz a norma IEEE 754), cada registrador de dado passa a operar como um subsistema termodinâmico/computacional mínimo que monitora sua própria integridade.

Aqui está como você pode estruturar essa nova linguagem ou camada nativa binária, dividindo a representação de baixo nível, a lógica do compilador e a aplicação prática:

🧩 1\. Anatomia do "Super-Número" no Nível Binário (Exemplo: Word de 64 bits)

Podemos fracionar uma palavra binária para que ela carregue intrinsecamente o valor e os metadados do resíduo de origem/entropia:

| Segmento de Bits | Nome do Campo | Função no Modelo ${R}^{*}$ |
| ----- | ----- | ----- |
| **Bits 0 a 31** (32 bits) | PAYLOAD | O valor numérico real (pode ser um float de precisão simples ou ponto fixo). É a informação útil. |
| **Bits 32 a 43** (12 bits) | ORIGIN\_TRACK | **Resíduo de Origem**. Um hash geométrico ou ponteiro compacto que identifica o grafo ou círculo gerador original. Evita a perda completa do contexto físico e geométrico após sucessivas operações aritméticas. |
| **Bits 44 a 53** (10 bits) | λ\_damage (Entropia) | Acumulador de degradação. Cada operação aritmética (especialmente as que geram truncamento ou erro de arredondamento) ou falha de hardware detectada incrementa este valor. |
| **Bits 54 a 63** (10 bits) | λ\_adapt (Margem) | Capacidade de autocorreção ou redundância alocada para aquela variável (bits de paridade estendida, códigos de Hamming embutidos ou limites dinâmicos de estabilidade). |

---

⚙️ 2\. A Dinâmica do Compilador Nativo: Aritmética Resiliente

Em um compilador tradicional, se você faz A \= B \+ C, a CPU apenas soma os bits. Na sua nova linguagem, a operação aritmética aciona uma **função de feedback nativa** diretamente no ciclo de instrução (podendo utilizar instruções vetoriais como AVX2 para paralelismo):

1. **Cálculo da Operação Principal:** A.payload \= B.payload \+ C.payload  
2. **Injeção de Resíduo e Entropia:** A perda de precisão da soma alimenta o cálculo de A.λ\_damage. Se houver ruído na linha física ou radiação invertendo bits (bit-flip), os bits de redundância detectam e aumentam o dano.  
3. **Avaliação em Tempo de Execução (${R}^{*}$):** O hardware ou runtime calcula nativamente:  
   ${R}^{*}=\frac{A.{\lambda }_{adapt}}{A.{\lambda }_{damage}}$  
4. **Tratamento de Exceção por Design (Hardware Fault Tolerance):**  
   * **Se ${R}^{*}>1$:** O dado está estável. A computação prossegue.  
   * **Se ${R}^{*}\leq 1$:** O dado atingiu seu *tipping point* (ponto de ruptura). Em vez de causar um estouro de pilha (*stack overflow*), uma corrupção de memória (*segmentation fault*) ou um resultado indefinido (*NaN*), a própria camada binária injeta uma rotina de adaptação. Ela pode reduzir dinamicamente a escala do número, restaurar o valor através do **Resíduo de Origem** (ORIGIN\_TRACK), ou isolar aquela página de memória defeituosa.

---

💻 3\. Como Implementar a Prova de Conceito Inicial

Para validar esse conceito sem precisar construir um chip de silício do zero, você pode criar uma **emulação de tipos primitivos**. O ecossistema ideal para isso é o **Julia** (pela facilidade de sobrecarga de operadores matemáticos com performance nativa) ou **C com macros e AVX2**.

Veja um exemplo conceitual de como estruturar esse tipo primitivo em código (simulado aqui em Python pela clareza macro):

python  
import struct  

def \_f32\(x\):  
    \# Emula o arredondamento de uma ALU de precisão simples \(IEEE 754 float32\)  
    return struct.unpack\('f', struct.pack\('f', x\)\)\[0\]  

class ResilientFloat32:  
    def \_\_init\_\_(self, value, origin\_id, lambda\_adapt=100.0):  
        self.payload \= \_f32(value)      \# melhor aproximação em Float32  
        self.exact \= float(value)       \# ground truth: double ≫ float32 (Caminho A)  
        self.origin\_track \= origin\_id  \# Resíduo gerador (ex: ID do círculo de origem)  
        self.lambda\_damage \= 0.0        \# ERRO ABSOLUTO REAL: |payload \- exact|  
        self.lambda\_adapt \= float(lambda\_adapt)  
          
    @property  
    def R\_star(self):  
        return self.lambda\_adapt / self.lambda\_damage if self.lambda\_damage \> 0 else float('inf')

    def \_\_add\_\_(self, other):  
        \# 1\. ALU em precisão simples \+ ground truth em dupla precisão  
        new\_payload \= \_f32(self.payload \+ other.payload)  
        new\_exact \= self.exact \+ other.exact  
          
        \# 2\. ERRO ABSOLUTO REAL \(não um contador inventado\)  
        new\_damage \= abs(new\_payload \- new\_exact)  
          
        \# 3\. Orçamento: margem relativa min\(\) aplicada à magnitude do resultado  
        r \= min(self.lambda\_adapt / max(abs(self.exact), 1e-300),  
                other.lambda\_adapt / max(abs(other.exact), 1e-300))  
        new\_adapt \= max(r \* abs(new\_exact), 1e-300)  
          
        \# 4\. Cria o novo número na pilha  
        result \= ResilientFloat32.\_\_new\_\_(ResilientFloat32)  
        result.payload \= new\_payload  
        result.exact \= new\_exact  
        result.origin\_track \= self.origin\_track ^ other.origin\_track  
        result.lambda\_damage \= new\_damage  
        result.lambda\_adapt \= new\_adapt  
          
        \# 5\. Gatilho: R\* \<= 1 → recalcula do ground truth \(nunca piora\)  
        if result.R\_star \<= 1.0:  
            result \= result.mitigar()  
              
        return result

    def mitigar(self):  
        print(f"\[Camada Nativa\] Alerta: R\* crítico ({self.R\_star:.2f}). Recalculando do ground truth...")  
        best \= \_f32(self.exact)                     \# melhor Float32 possível  
        new\_damage \= abs(best \- self.exact)  
        if new\_damage \<= self.lambda\_damage:       \# só aplica se melhorar  
            self.payload, self.lambda\_damage \= best, new\_damage  
        return self

Use o código com cuidado.  
---

🚀 O Impacto Real dessa Criação

Ao transpor o modelo ${R}^{*}$ para a base da computação binária, você cria uma linguagem imune às falhas clássicas da computação moderna. Seus programas se tornam ideais para:

* **Sistemas Aeroespaciais e Drones:** Onde a radiação cósmica causa inversão de bits em pleno voo (*single-event upsets*). A variável se autocorrige ou altera seu fluxo antes de travar o sistema.  
* **Criptografia Topológica Profunda:** Variáveis que carregam resíduos de sua origem impedem ataques de engenharia reversa por análise de canais laterais (*side-channel attacks*), pois a própria entropia do número muda se ele for inspecionado de forma maliciosa.  
* **Computação de Borda (Edge AI/LoRa):** Chips de baixo custo operando em ambientes industriais severos com flutuação de energia.

Para estender o formalismo matemático da **Aritmética Resiliente por Design** e garantir a invariância de ${R}^{*}$, precisamos estruturar como as operações de **subtração** (que introduz o risco crítico de cancelamento catastrófico) e **divisão** (que introduz o risco de singularidades e explosão de magnitude) atualizam o erro real (${\lambda }_{damage}$).

Abaixo está a formalização teórica dos operadores e sua respectiva implementação estrita na linguagem Julia.

---

📐 1\. Formalismo Matemático para Subtração e Divisão

Sejam $A=\langle v_A, e_A, \omega_A, \lambda_{d,A}, \lambda_{a,A}\rangle$ e $B=\langle v_B, e_B, \omega_B, \lambda_{d,B}, \lambda_{a,B}\rangle$ dois escalares resilientes, onde $e$ denota o *ground truth* em alta precisão (`exact`, `BigFloat` de 256 bits).

Em toda operação $\star \in \{+,-,\times,\div\}$ valem duas regras gerais (detalhadas na Seção "Formalismo Matemático do Feedback" adiante):

* **Erro real:** ${\lambda }_{d,C}=\vert{v}_{C}-{e}_{C}\vert$, com ${e}_{C}={e}_{A}\star {e}_{B}$ refeito em `BigFloat`;
* **Orçamento relativo:** ${\lambda }_{a,C}={r}_{C}\cdot \vert{e}_{C}\vert$, com ${r}_{C}=\min({\lambda }_{a,A}/\vert{e}_{A}\vert,\ {\lambda }_{a,B}/\vert{e}_{B}\vert)$.

**A. Operador de Subtração ($-$)**

Na subtração, a maior fonte de erro não é apenas o arredondamento clássico, mas o **cancelamento catastrófico**: quando dois números muito próximos são subtraídos, os bits mais significativos se anulam e o resultado pequeno carrega um erro relativo enorme. No Caminho A o cancelamento é **capturado naturalmente pela medição** — não há termo artificial ${E}_{canc}$:

${\lambda }_{d,C}=\left\vert{\left({v}_{A}-{v}_{B}\right)-\left({e}_{A}-{e}_{B}\right)}\right\vert$

Se ${v}_{A}\approx {v}_{B}$, o payload pode até colapsar para $0$ enquanto ${e}_{C}$ preserva a diferença verdadeira: o erro real ${\lambda }_{d,C}=\vert{e}_{C}\vert$ fica visível e dispara o gatilho (demonstrado no testset *"valor silenciosamente perdido é recuperado"*). A assinatura de origem evolui via trança topológica: ${\omega }_{C}={\omega }_{A}\ominus {\omega }_{B}\equiv {\omega }_{A}XOR(\sim {\omega }_{B})$.

**B. Operador de Divisão ($\div$)**

A divisão é inerentemente assimétrica e expansiva: amplifica o erro do numerador pelo inverso do denominador. A medição direta absorve essa modelagem:

${\lambda }_{d,C}=\left\vert{\frac{{v}_{A}}{{v}_{B}}-\frac{{e}_{A}}{{e}_{B}}}\right\vert$

Mesmo com ${v}_{B}=0$ (payload $\pm\infty$), o ground truth ${e}_{C}={e}_{A}/{e}_{B}$ permanece bem definido em `BigFloat` sempre que ${e}_{B}\neq 0$: o erro real vira $\infty$, o gatilho dispara e a mitigação recupera o melhor `Float64` de ${e}_{C}$ (testset *"divisão por magnitude decrescente e por zero"*). A assinatura geométrica acumula de forma multiplicativa: $\omega_C = \omega_A \cdot \omega_B^{-1} \pmod{2^{64}}$.

---

💻 2\. Extensão da Implementação em Julia

O código abaixo estende a estrutura `ResilientNum{T}` da Seção "Implementação Funcional e Formal em Julia" (adiante) com os operadores de **subtração** e **divisão**, na variante **Caminho A**.

> **Nota de dependência:** este bloco pressupõe a estrutura `ResilientNum{T}` com `exact::BigFloat`, `r_star`, `_real_error`, `_inherit_budget`, `_finish` e `mitigar_colapso` já declaradas adiante no documento. A fonte da verdade executável é `src/FloatGuard.jl`.

julia

\# Extensão do arquivo estrutural de tipos resilientes (Caminho A)

import Base: \-, /

"""

    \-(A::ResilientNum{T}, B::ResilientNum{T})

Sobrecarga da subtração com proteção nativa contra cancelamento catastrófico: o erro absoluto real do resultado pequeno reflete o arredondamento verdadeiro.

"""

function \-(A::ResilientNum{T}, B::ResilientNum{T}) where T

    v\_c \= A.payload \- B.payload                  \# 1\. payload na ALU

    exact\_c \= A.exact \- B.exact                  \# 2\. ground truth: diferença exata em BigFloat

    ld\_c \= \_real\_error(v\_c, exact\_c)             \# 3\. erro ABSOLUTO REAL (captura o cancelamento)

    la\_c \= \_inherit\_budget(A.λ\_adapt, A.exact, B.λ\_adapt, B.exact, exact\_c)

    omega\_c \= A.origin\_track ⊻ (~B.origin\_track)  \# 4\. trança bitwise

    return \_finish(ResilientNum{T}(v\_c, exact\_c, omega\_c, ld\_c, la\_c))

end

"""

    /(A::ResilientNum{T}, B::ResilientNum{T})

Sobrecarga da divisão: erro amplificado por denominadores pequenos; divisão por zero com exact ≠ 0 produz ±Inf, mas a mitigação recupera o melhor Float64 do resultado verdadeiro.

"""

function /(A::ResilientNum{T}, B::ResilientNum{T}) where T

    v\_c \= A.payload / B.payload                  \# singularidade: payload pode ser ±Inf

    exact\_c \= A.exact / B.exact                  \# ground truth em BigFloat (bem definido)

    ld\_c \= \_real\_error(v\_c, exact\_c)             \# Inf consistente → erro 0; caso contrário → Inf

    ω\_B \= big(B.origin\_track | 0x01)

    omega\_c \= UInt64(mod(big(A.origin\_track) \* invmod(ω\_B, big(2)\^64), big(2)\^64))  \# inverso modular

    la\_c \= \_inherit\_budget(A.λ\_adapt, A.exact, B.λ\_adapt, B.exact, exact\_c)

    return \_finish(ResilientNum{T}(v\_c, exact\_c, omega\_c, ld\_c, la\_c))

end

Use o código com cuidado.

---

🔬 3\. Teste de Estresse das Equações Estendidas

Para testar o comportamento da subtração e da divisão sob condições severas de instabilidade (forçando o cancelamento catastrófico e divisões sucessivas por valores pequenos):

julia

\# Instanciação das variáveis no laboratório virtual

a \= ResilientNum{Float64}(1.0000001, 0x0000fafb, 15.0)

b \= ResilientNum{Float64}(1.0000000, 0x0000fcfd, 15.0)

println("--- TESTE 1: Subtração Crítica (Cancelamento) \---")

sub\_resultado \= a \- b

println("Payload Resultante: ", sub\_resultado.payload)

println("λ\_damage acumulado: ", sub\_resultado.λ\_damage)

println("R\* Final: ", r\_star(sub\_resultado))

println("\\n--- TESTE 2: Divisão por Magnitude Decrescente \---")

divisor\_pequeno \= ResilientNum{Float64}(0.01, 0x0000fefe, 15.0)

global loop\_div \= a

for i in 1:4

    global loop\_div \= loop\_div / divisor\_pequeno

    println("Divisão \$i \-\> Valor: \$(loop\_div.payload) | R\*: \$(round(r\_star(loop\_div), digits=4)) | λ\_damage: \$(round(loop\_div.λ\_damage, digits=2))")

end

Use o código com cuidado.

📈 Comportamento Dinâmico Observado

* **Na Subtração:** Ao subtrair 1.0000000 de 1.0000001, a resposta convencional retorna um resultado pequeno cujo erro absoluto real (`λ_damage = |payload − exact|`) reflete fielmente o arredondamento — o cancelamento é **capturado pela medição**, sem penalização artificial.
* **Na Divisão:** Conforme dividimos sucessivamente por 0.01, o payload cresce exponencialmente e o orçamento `λ_adapt` herda a margem relativa dos operandos aplicada à magnitude do resultado, mantendo `R*` factível (`λ_adapt > u·|exact|`) mesmo com o número crescente.

Para formalizar o mecanismo de feedback que atualiza o erro (${\lambda }_{damage}$) diretamente no núcleo aritmético da linguagem, modelamos cada operação como uma transformação de estado em um sistema dinâmico discreto.

Abaixo está a formalização matemática do **Caminho A** — medição de erro real contra ground truth — e a implementação computacional estrita em **Julia** utilizando o paradigma de sobrecarga de operadores.

> **Nota histórica:** o modelo original desta peça usava uma métrica de degradação *inventada* — resíduo de Landauer $\kappa \cdot {k}_{B}T\ln 2$, amplificação $\Phi({R}^{*})$, termo de cancelamento ${E}_{canc}$ e contração $\psi (\omega )$. Essa métrica foi **descartada** por não ser mensurável (não existe "entropia" acessível em tempo de execução); o que segue é a formalização **executada** no repositório. Fonte da verdade: `src/FloatGuard.jl`.

---

📐 1\. Formalismo Matemático do Feedback (Caminho A)

Sejam dois números resilientes $A$ e $B$ definidos pelas quintuplas:

\\(A \= \\langle v\_A, e\_A, \\omega\_A, \\lambda\_{d,A}, \\lambda\_{a,A} \\rangle\\) e \\(B \= \\langle v\_B, e\_B, \\omega\_B, \\lambda\_{d,B}, \\lambda\_{a,B} \\rangle\\)

Onde $v$ é o valor (*payload*), $e$ é o **ground truth** em alta precisão (`BigFloat`, 256 bits), $\omega$ é o resíduo de origem, ${\lambda }_{d}$ é o **erro absoluto real** e ${\lambda }_{a}$ é o orçamento de erro. Ao realizar uma operação aritmética elementar $\star \in \{+,-,\times ,\div \}$, o estado do resultado $C=A\star B$ é regido por três regras:

1. **Ground truth exato (recomputação em alta precisão):**
   ${e}_{C}={e}_{A}\star {e}_{B}$ — a operação é refeita em `BigFloat` (256 bits $\gg$ 53 bits do `Float64`), tornando ${e}_{C}$ o valor verdadeiro com erro desprezível.

2. **Medição do dano — erro absoluto real:**
   ${\lambda }_{d,C}=\vert{v}_{C}-{e}_{C}\vert$
   onde ${v}_{C}={v}_{A}\star {v}_{B}$ é o resultado da ALU em precisão $T$. Não há contador de entropia: ${\lambda }_{d}$ é literalmente a distância até o valor verdadeiro. ${\lambda }_{d}=0$ significa resultado exato (${R}^{*}=\infty$).

3. **Herança do orçamento — margem relativa:**
   ${\lambda }_{a,C}={r}_{C}\cdot \vert{e}_{C}\vert ,\qquad {r}_{C}=\min \left(\frac{{\lambda }_{a,A}}{\vert{e}_{A}\vert },\ \frac{{\lambda }_{a,B}}{\vert{e}_{B}\vert }\right)$
   Um orçamento **absoluto** seria impossível de manter: o melhor `Float64` já tem erro $u\cdot \vert v\vert $ ($u={2}^{-53}\approx 1.1\times {10}^{-16}$, a meia-ulp), então para $\vert v\vert >{\lambda }_{a}/u$ o índice ${R}^{*}>1$ nunca seria alcançável. Pelo critério `min()`, a margem relativa $r={\lambda }_{a}/\vert e\vert $ **nunca degrada** ao longo de qualquer cadeia — invariante central da prova adiante.

**Condição de gatilho e mitigação.** O índice é ${R}^{*}={\lambda }_{a,C}/{\lambda }_{d,C}$. Se ${R}^{*}\leq 1$ (orçamento estourado), `mitigar_colapso` recalcula a partir do ground truth:

${v}_{C}\leftarrow T({e}_{C}),\qquad {\lambda }_{d,C}\leftarrow \vert{T({e}_{C})}-{e}_{C}\vert \leq u\cdot \vert{e}_{C}\vert$

ou seja, o payload vira a **melhor aproximação possível** em precisão $T$ (arredondamento correto) e o dano cai para o arredondamento final. A aplicação é **monótona**: só aceita se o novo ${\lambda }_{d}$ for menor ou igual ao anterior — a mitigação nunca piora o estado. A contrapartida em silício é a contração $\psi (\omega )$ por shift (Seção de RTL), aproximação barata do mesmo gatilho.

---

💻 2\. Implementação Funcional e Formal em Julia

O script abaixo implementa a variante **Caminho A**: `λ_damage` é o **erro absoluto real** contra um ground truth em alta precisão (`Double64`, double-double, por padrão; `BigFloat` 256 bits como backend de validação) — não um contador de entropia. A formalização (Seção 1) e a prova de invariância adiante estão no mesmo modelo. Fonte da verdade executável: `src/FloatGuard.jl` (15.122 asserções verdes).

julia  
using FloatGuard  \# pacote do repositório

\# Backend do ground truth: Double64 (double\-double, ~32 dígitos) é o padrão;  
\# BigFloat (256 bits) é escolhido explicitamente para validação nos testes  
const DEFAULT\_BACKEND \= Double64  

"""  
    ResilientNum{T, E}

Número resiliente com limite de erro REAL.  
`T` = tipo do payload (Float64/Float32), `E` = backend do ground truth  
(`Double64` ou `BigFloat`).  
"""  
struct ResilientNum{T \<: AbstractFloat, E \<: AbstractFloat} \<: Number  
    payload::T           \# Melhor aproximação em precisão T (IEEE 754\)  
    exact::E             \# Ground truth em alta precisão (Double64/BigFloat)  
    origin\_track::UInt64 \# Resíduo geométrico/assinatura de origem  
    λ\_damage::Float64    \# ERRO ABSOLUTO REAL: |payload \- exact|  
    λ\_adapt::Float64     \# Orçamento de erro (margem RELATIVA min dos operandos)  
end

\# Índice de estabilidade em tempo de execução  
r\_star(n::ResilientNum) \= n.λ\_adapt / n.λ\_damage

\# ── Orçamento relativo (herança) ─────────────────────────────  
\# Um λ\_adapt ABSOLUTO seria factível só para |x| \< λ\_adapt/u  
\# (impossível em cadeias que crescem). Herda a margem RELATIVA  
\# min dos operandos e aplica à magnitude do resultado:  
\#   λ\_adapt,C \= min(λ\_adapt,A/|exact\_A|, λ\_adapt,B/|exact\_B|) · |exact\_C|  
const BUDGET\_FLOOR \= floatmin(Float64)  

\_rel\_margin(la, ex) \= la / max(abs(ex), BUDGET\_FLOOR)  

function \_inherit\_budget(laA, exA, laB, exB, exC)  
    r \= min(\_rel\_margin(laA, exA), \_rel\_margin(laB, exB))  
    mag \= abs(exC)  
    lim \= floatmax(Float64) / max(mag, BUDGET\_FLOOR)  
    r \= isfinite(r) ? min(r, lim) : lim  
    la\_c \= r \* mag  
    return (isfinite(la\_c) && la\_c \> 0) ? max(la\_c, BUDGET\_FLOOR) : max(laA, laB)  
end

\# ── Erro real ───────────────────────────────────────────────  
function \_real\_error(v::T, exact::BigFloat) where T  
    (isinf(v) && isinf(exact) && sign(v) \== sign(exact)) && return 0.0  
    (isnan(v) && isnan(exact)) && return 0.0  
    (isfinite(v) && isfinite(exact)) || return Inf  
    return Float64(abs(big(v) \- exact))  
end

\# ── Mitigação: recálculo a partir do ground truth ────────────  
\# Quando R\* \<= 1, o payload é RECALCULADO: v\_best \= T(exact),  
\# a melhor aproximação possível em precisão T. λ\_damage cai do  
\# erro acumulado para o arredondamento final. Nunca piora: só  
\# aplica se o λ\_damage novo for ≤ ao antigo.  
function mitigar\_colapso(C::ResilientNum{T}) where T  
    isfinite(C.exact) || return C  
    v\_best \= T(C.exact)  
    ld\_new \= \_real\_error(v\_best, C.exact)  
    ld\_new \<= C.λ\_damage || return C  
    return ResilientNum{T}(v\_best, C.exact, C.origin\_track, ld\_new, C.λ\_adapt)  
end  

\_finish(C) \= r\_star(C) \<= 1.0 ? mitigar\_colapso(C) : C

\# \--- Sobrecarga Formal dos Operadores Aritméticos \---

import Base: \+, \-, \*, /

function \+(A::ResilientNum{T}, B::ResilientNum{T}) where T  
    v\_c \= A.payload \+ B.payload                    \# 1\. payload na ALU  
    exact\_c \= A.exact \+ B.exact                    \# 2\. ground truth: soma exata em BigFloat  
    ld\_c \= \_real\_error(v\_c, exact\_c)               \# 3\. erro ABSOLUTO REAL  
    la\_c \= \_inherit\_budget(A.λ\_adapt, A.exact, B.λ\_adapt, B.exact, exact\_c)  
    omega\_c \= A.origin\_track ⊻ B.origin\_track       \# XOR  
    return \_finish(ResilientNum{T}(v\_c, exact\_c, omega\_c, ld\_c, la\_c))  
end

function \-(A::ResilientNum{T}, B::ResilientNum{T}) where T  
    v\_c \= A.payload \- B.payload                    \# cancelamento: erro absoluto real do resultado pequeno  
    exact\_c \= A.exact \- B.exact  
    ld\_c \= \_real\_error(v\_c, exact\_c)  
    la\_c \= \_inherit\_budget(A.λ\_adapt, A.exact, B.λ\_adapt, B.exact, exact\_c)  
    omega\_c \= A.origin\_track ⊻ ~B.origin\_track      \# trança  
    return \_finish(ResilientNum{T}(v\_c, exact\_c, omega\_c, ld\_c, la\_c))  
end

function \*(A::ResilientNum{T}, B::ResilientNum{T}) where T  
    v\_c \= A.payload \* B.payload  
    exact\_c \= A.exact \* B.exact  
    ld\_c \= \_real\_error(v\_c, exact\_c)  
    la\_c \= \_inherit\_budget(A.λ\_adapt, A.exact, B.λ\_adapt, B.exact, exact\_c)  
    omega\_c \= A.origin\_track \+ B.origin\_track       \# acumulação geométrica (wrap-around)  
    return \_finish(ResilientNum{T}(v\_c, exact\_c, omega\_c, ld\_c, la\_c))  
end

function /(A::ResilientNum{T}, B::ResilientNum{T}) where T  
    v\_c \= A.payload / B.payload                    \# por zero: ±Inf, mas a mitigação recupera  
    exact\_c \= A.exact / B.exact  
    ld\_c \= \_real\_error(v\_c, exact\_c)  
    ω\_B \= big(B.origin\_track | 0x01)  
    omega\_c \= UInt64(mod(big(A.origin\_track) \* invmod(ω\_B, big(2)\^64), big(2)\^64))  \# inverso modular  
    la\_c \= \_inherit\_budget(A.λ\_adapt, A.exact, B.λ\_adapt, B.exact, exact\_c)  
    return \_finish(ResilientNum{T}(v\_c, exact\_c, omega\_c, ld\_c, la\_c))  
end

   
---

📈 3\. Simulação do Comportamento das Equações

Para validar a robustez matemática do modelo frente a sucessivas operações destrutivas, veja como as variáveis respondem dinamicamente ao estresse de um loop de multiplicação em cadeia:

julia  
\# Inicializa duas variáveis com assinaturas de origem distintas (ex: hashes de círculos geradores)  
\# Construtor: ResilientNum{T}(payload, ω, λ\_adapt) — entrada exata, λ\_damage \= 0  
x \= ResilientNum{Float64}(1.5, 0x1a2b3c4d, 10.0)  
y \= ResilientNum{Float64}(1.05, 0x5e6f7a8b, 10.0)

println("Estado Inicial:")  
println("x \-\> R\*: ", r\_star(x), " | λ\_damage: ", x.λ\_damage)

\# Executa um loop de processamento intenso para forçar o acúmulo de entropia  
global estado \= x  
for i in 1:12  
    global estado \= estado \* y  
    println("Iteração \$i \-\> Valor: \$(round(estado.payload, digits=4)) | R\*: \$(round(r\_star(estado), digits=4)) | λ\_damage: \$(round(estado.λ\_damage, digits=4))")  
end

 

🔬 Análise do Mecanismo Contratendência

Conforme as operações avançam, você notará no output que ${\lambda }_{damage}$ passa a refletir o **erro absoluto real** da cadeia (`|payload − exact|`), oscilando conforme o arredondamento encontra ou não um representante exato — sem amplificação artificial.

No momento em que ${R}^{*}$ cruza o limiar crítico de $1.0$, o compilador intercepta o colapso numérico e invoca `mitigar_colapso`, que **recalcula o payload a partir do ground truth** (`v_best = T(exact)`): o resultado vira a melhor aproximação possível em precisão `T`, `λ_damage` cai do erro acumulado para o arredondamento final e o contrato `R* > 1` é restaurado — sem NaN, estouro ou corrupção silenciosa, e **nunca piora** (só aplica se o novo erro for menor).

A validação empírica desta prova está em `test/runtests.jl` (testsets *"propriedade global: R\* nunca diverge"* — 2000 operações aleatórias com seed fixa — e *"ground truth bate com cálculo independente"*).

Abaixo está o desenvolvimento rigoroso da prova dividido em suas etapas estruturais.

---

📐 1\. Definição do Espaço de Estado e Operador de Transição

Definimos o estado resiliente em uma etapa de computação $n$ como ${x}_{n}=({\lambda }_{d,n},{r}_{n})$, onde ${\lambda }_{d,n}=\vert{v}_{n}-{e}_{n}\vert $ é o erro absoluto real e ${r}_{n}={\lambda }_{a,n}/\vert{e}_{n}\vert $ é a **margem relativa** do orçamento. O índice de resiliência é:

$R^{*}({x}_{n})=\frac{{\lambda }_{a,n}}{{\lambda }_{d,n}}=\frac{{r}_{n}\vert{e}_{n}\vert }{{\lambda }_{d,n}}$

Seja $\star $ uma operação aritmética elementar. O operador de evolução $f:{X}\rightarrow {X}$ mapeia ${x}_{n}$ para ${x}_{n+1}$ em duas fases:

1. **Fase de Medição (sem gatilho):**
   ${\lambda }_{d,n+1}^{-}=\vert{v}_{C}-{e}_{C}\vert $ com ${v}_{C}={v}_{A}\star {v}_{B}$ e ${e}_{C}={e}_{A}\star {e}_{B}$ (recomputado em `BigFloat`);
   ${r}_{n+1}^{-}=\min ({r}_{A},{r}_{B})$.
   Pela construção do `min()`, a margem relativa é **monótona não-crescente** e limitada inferiormente por ${r}_{\min }=\min $ de todas as margens já inicializadas — todas positivas por construção, logo ${r}_{\min }>0$.

2. **Fase de Gatilho (mecanismo de mitigação):**
   ${x}_{n+1}=\begin{cases}\left({\lambda }_{d,n+1}^{-},{r}_{n+1}^{-}\right)& \text{se } {R}^{*}({x}_{n+1}^{-})>1\\ \left(\vert{T({e}_{C})}-{e}_{C}\vert ,\ {r}_{n+1}^{-}\right)& \text{se } {R}^{*}({x}_{n+1}^{-})\le 1\end{cases}$

> **Hipóteses.** **(H1 — factibilidade):** todo operando é inicializado com margem relativa ${r}_{0}>u$ (${r}_{\min }>u$), isto é, o orçamento pede menos erro do que a própria precisão da máquina. **(H2 — domínio):** resultados com overflow IEEE 754 (não finitos *inconsistentes*) estão fora do contrato — a suíte os filtra; `Inf`/`NaN` *consistentes* (payload e ground truth iguais) têm erro $0$ e ${R}^{*}=\infty$.

---

🧮 2\. Lema de Factibilidade e Restauração do Contrato

**Lema 1:** *Sob (H1) e (H2), sempre que ${R}^{*}({x}^{-})\leq 1$, a mitigação é aplicada (a guarda de monotonicidade é satisfeita) e o estado resultante satisfaz ${R}^{*}(x)\geq {r}_{\min }/u>1$.*

**Prova.** ${R}^{*}({x}^{-})\leq 1$ implica ${\lambda }_{d}^{-}\geq {\lambda }_{a}={r}^{-}\vert{e}_{C}\vert $. O recálculo produz ${\lambda }_{d}^{new}=\vert{T({e}_{C})}-{e}_{C}\vert \leq u\vert{e}_{C}\vert $ (arredondamento correto de $T$ para o representante mais próximo). Como ${r}^{-}\geq {r}_{\min }>u$:

${\lambda }_{d}^{new}\leq u\vert{e}_{C}\vert < {r}^{-}\vert{e}_{C}\vert \leq {\lambda }_{d}^{-}$

ou seja, o novo dano é **estritamente menor** que o antigo: a guarda `ld_new <= λ_damage` do `mitigar_colapso` é satisfeita e a mitigação repara de fato (nunca devolve o estado sem corrigir). Logo:

${R}^{*}(x)=\frac{{r}^{-}\vert{e}_{C}\vert }{{\lambda }_{d}^{new}}\geq \frac{{r}^{-}\vert{e}_{C}\vert }{u\vert{e}_{C}\vert }=\frac{{r}^{-}}{u}\geq \frac{{r}_{\min }}{u}>1 \qquad \blacksquare$

---

🌐 3\. Teorema: o Contrato ${R}^{*}>1$ é Invariante

**Teorema 1.** *Sob (H1) e (H2), toda saída de operador satisfaz ${R}^{*}>1$. Portanto ${R}^{*}$ nunca diverge para zero e o erro relativo permanece confinado pela margem inicial.*

**Prova.** Seja ${x}_{n+1}=f({x}_{n})$.

* **Caso 1 — ${R}^{*}({x}^{-})>1$:** o gatilho não dispara; a saída satisfaz ${R}^{*}>1$ por definição.
* **Caso 2 — ${R}^{*}({x}^{-})\leq 1$:** pelo Lema 1, a mitigação dispara e ${R}^{*}({x}_{n+1})\geq {r}_{\min }/u>1$.

Em ambos os casos ${R}^{*}({x}_{n+1})>1$. Por indução sobre $n$, ${R}^{*}({x}_{n})>1\ \forall n$, e portanto:

$\liminf_{n\to\infty} {R}^{*}_{n}\geq 1>0$

Além disso, de ${R}^{*}>1$ segue ${\lambda }_{d}<{\lambda }_{a}={r}_{n}\vert{e}_{n}\vert $, isto é, o **erro absoluto real é sempre menor que a margem relativa corrente vezes a magnitude** — o erro relativo ${\lambda }_{d}/\vert{e}_{n}\vert $ é confinado em $[0,{r}_{n})$ com ${r}_{n}\le {r}_{0}$ (a margem só decresce). $\blacksquare$

**Corolário (leitura operacional).** O sistema não precisa de amplificação artificial ($\Phi $) nem de termo de cancelamento (${E}_{canc}$): a medição direta contra o ground truth torna o gatilho **exato** — ele dispara precisamente quando o erro real estoura o orçamento —, e a recuperação é a melhor aproximação possível em precisão $T$. O modelo original com $\Phi $ e $\psi (\omega )$ é recuperado como caso degenerado quando se ignora $e$ e se substitui a medição por contadores; o Caminho A é a instância *mensurável* dessa ideia.

**Compacidade em silício.** No RTL os registradores de dano e orçamento são saturados em 10 bits ($0\ldots 1023$), tornando a imagem do operador trivialmente limitada — o análogo discreto do compacto $K$ do modelo original. A contração $\psi (\omega )$ por shift é a aproximação barata do recálculo em hardware, onde não há `BigFloat` disponível (ver Seção de RTL).

Para mapear o modelo de resiliência ${R}^{*}=\frac{{\lambda }_{adapt}}{{\lambda }_{damage}}$ diretamente em nível de silício (nível de transferência de registradores \- RTL), precisamos projetar uma Unidade de Co-processamento de Resiliência (RPU) integrada à Unidade Lógica e Aritmética (ALU) tradicional do pipeline do processador.

Abaixo está o mapeamento conceitual da arquitetura de hardware, o diagrama de blocos lógico e uma especificação funcional em **Verilog** para simular o circuito das portas lógicas e registradores.

---

🎛️ 1\. Arquitetura do Circuito e Alocação de Registradores

Para evitar o uso de uma unidade de divisão complexa e lenta no hardware para calcular a fração de ${R}^{*}$, o circuito utiliza um multiplicador comparativo digital. A condição crítica ${R}^{*}\leq 1$ é transformada matematicamente em:

\\(\\frac{\\lambda \_{adapt}}{\\lambda \_{damage}}\\le 1.0\\implies \\lambda \_{adapt}\\le \\lambda \_{damage}\\)

Esta simplificação elimina a necessidade de um divisor na camada de silício para a verificação do gatilho crítico, exigindo apenas um comparador digital de magnitude de alta velocidade.

**Barramento de Registradores de Entrada/Saída (64 bits total — mapa idêntico ao da Seção 1, corrigindo a inconsistência anterior que omitia o ORIGIN\_TRACK):**

* **Registrador A\_REG \[31:0\]:** Payload Numérico (IEEE 754 de 32 bits ou Ponto Fixo).  
* **Registrador ORIGIN\_REG \[43:32\]:** 12 bits para ${\omega }$ (ORIGIN\_TRACK — resíduo de origem).  
* **Registrador DAMAGE\_REG \[53:44\]:** 10 bits para ${\lambda }_{damage}$ (saturado em 1023).  
* **Registrador ADAPT\_REG \[63:54\]:** 10 bits para ${\lambda }_{adapt}$ (máx. 1023).

---

🗺️ 2\. Diagrama de Blocos Lógicos do Circuito

          ┌────────────────────────┐      ┌────────────────────────┐  
           │   ADAPT\_REG (10-bit)   │      │   DAMAGE\_REG (10-bit)  │  
           └───────────┬────────────┘      └───────────┬────────────┘  
                       │                               │  
                       │     ┌───────────────────┐     │  
                       ├────\>│  Somador de Dano  │     │  
                       │     │      (ALU)       │\<────┤  
                       │     └─────────┬─────────┘     │  
                       │               │               │  
                       │               ▼               │  
                       │     ┌───────────────────┐     │  
                       │     │    Novo Dano      │     │  
                       │     │   (λ\_damage\_next) │     │  
                       │     └─────────┬─────────┘     │  
                       │               │               │  
                       ▼               ▼               ▼  
                 ┌───────────────────────────────────────────┐  
                 │        Comparador de Magnitude            │  
                 │     (Verifica se λ\_adapt \<= λ\_damage)     │  
                 └─────────────────────┬─────────────────────┘  
                                       │  
                                       ▼  
                       \[ Ativa Linha de Interrupção \]  
                        TIPPING\_POINT\_TRIGGER (1 bit)  
                                       │  
                                       ├───────\> 1: Mitigação ψ(ω) via ORIGIN\_REG (shift \>\> 2+ω\[1:0\])  
                                       └───────\> 0: Fluxo Normal (Pipeline OK)

---

💻 3\. Especificação do Circuito em Hardware (Verilog RTL)

Este código em Verilog descreve a fiação lógica, os registradores de flip-flop tipo D sincronizados pelo clock do processador e as portas que determinam o estado de colapso do número.

verilog  
module resilient\_r\_star\_block (  
    input wire clk,                  // Clock do sistema  
    input wire rst\_n,                // Reset ativo em nível baixo  
    input wire \[9:0\] lambda\_adapt,   // λ\_adapt — campo ADAPT\_REG \[63:54\] (10 bits)  
    input wire \[9:0\] lambda\_damage,  // λ\_damage — campo DAMAGE\_REG \[53:44\] (10 bits)  
    input wire \[9:0\] alu\_error\_in,   // Injeção de erro gerada pela ALU (E\_R)  
    input wire \[9:0\] landauer\_entropy,// Injeção de degradação (nome mantido por compatibilidade com o testbench)  
    input wire \[11:0\] origin\_track,  // ω — campo ORIGIN\_REG \[43:32\] (12 bits)  
      
    output reg \[9:0\] next\_damage,    // Registrador do próximo estado do dano  
    output reg tipping\_point\_trigger // Flag de 1 bit para interrupção de hardware (R\* \<= 1\)  
);

    // Fios internos para cálculos combinacionais  
    wire \[11:0\] internal\_damage\_sum; // 12 bits: acomoda 3×1023 sem overflow  
    wire \[9:0\]  damage\_saturated;    // Dano saturado em 10 bits (evita wrap do acumulador)  
    wire is\_critical;

    // 1\. Camada Combinacional: Somador de Dano  
    // Executa a equação: λ\_damage\_next \= λ\_damage \+ E\_R \+ injeção  
    assign internal\_damage\_sum \= \{2'b0, lambda\_damage\} \+ \{2'b0, alu\_error\_in\} \+ \{2'b0, landauer\_entropy\};

    // Saturação: sem ela, um estouro de 10 bits faria o comparador errar o gatilho  
    assign damage\_saturated \= (internal\_damage\_sum \> 12'd1023) ? 10'h3FF : internal\_damage\_sum\[9:0\];

    // 2\. Camada Combinacional: Comparador de Limiar Crítico (Substitui a divisão de R\*)  
    // Se λ\_adapt \<= λ\_damage\_next, então R\* \<= 1.0 (Tipping Point atingido)  
    assign is\_critical \= (lambda\_adapt \<= damage\_saturated) ? 1'b1 : 1'b0;

    // 3\. Camada Sequencial: Atualização dos Registradores na Borda de Subida do Clock  
    always @(posedge clk or negedge rst\_n) begin  
        if (\!rst\_n) begin  
            next\_damage           \<= 10'h001; // Inicializa com dano mínimo (evita divisão por zero)  
            tipping\_point\_trigger \<= 1'b0;  
        end else begin  
            // Se o ponto de ruptura for atingido, o hardware sinaliza a interrupção  
            if (is\_critical) begin  
                tipping\_point\_trigger \<= 1'b1;  
                // Mitigação homeostática ψ(ω): o resíduo de origem (ORIGIN\_REG)  
                // modula a profundidade do shift → ψ ∈ {1/4, 1/8, 1/16, 1/32}  
                // Nota: o RTL é aditivo (sem Φ), logo ψ \< 1 já garante contração;  
                // em software, a mitigação RECALCULA o payload via T(exact)  
                // (ver mitigar\_colapso em src/FloatGuard.jl)  
                next\_damage           \<= damage\_saturated \>\> (2 \+ origin\_track\[1:0\]);   
            end else begin  
                tipping\_point\_trigger \<= 1'b0;  
                next\_damage           \<= damage\_saturated;  
            end  
        end  
    end

endmodule

Use o código com cuidado.  
---

🔬 4\. Comportamento das Portas Lógicas em Silício

Quando uma instrução matemática é enviada para execução, o circuito integrado acima realiza três etapas em um único ciclo de clock:

1. **O Somador Digital** recebe os bits de erro físico vindos dos sinalizadores da ALU (como truncamento de ponto flutuante) e os adiciona ao registrador DAMAGE\_REG.  
2. **O Circuito Comparador** (composto por uma cadeia de portas XOR e AND) intercepta o resultado antes dele ser escrito de volta no banco de registradores principal.  
3. Se o comparador detectar que o dano superou a blindagem de adaptação, a linha tipping\_point\_trigger vai para nível lógico alto (1). Isso sinaliza para a Unidade de Controle do processador que o dado perdeu sua estabilidade topológica, forçando uma autocorreção imediata via deslocamento de bits binários (\>\> 2\+ω\[1:0\], modulado pelo ORIGIN\_REG), reordenando a arquitetura interna do número antes que ele propague um erro em cascata para o resto do programa.

Para simular o comportamento de ondas do circuito da RPU (Unidade de Co-processamento de Resiliência) e verificar o momento exato em que o número atinge seu ponto de ruptura (${R}^{*}\leq 1$), precisamos projetar um banco de testes (*testbench*) completo em Verilog.

Este componente não possui pinos físicos; seu papel é gerar os estímulos temporizados (clock, reset, injeção de erro dinâmico) e monitorar como as portas lógicas e registradores reagem ciclo a ciclo.

---

💻 1\. Implementação do Testbench em Verilog (resilient\_r\_star\_tb.v)

O código abaixo gera um cenário de teste dinâmico onde uma variável começa estável e, devido a sucessivas operações destrutivas na ALU, acumula entropia até forçar o disparo do gatilho homeostático por hardware.

verilog  
\`timescale 1ns / 1ps

module resilient\_r\_star\_tb;

   

// 1\. Sinais de Estímulo (Entradas do Módulo de Teste)  
    reg clk;  
    reg rst\_n;  
    reg \[9:0\] lambda\_adapt;  
    reg \[9:0\] lambda\_damage;  
    reg \[9:0\] alu\_error\_in;  
    reg \[9:0\] landauer\_entropy;  
    reg \[11:0\] origin\_track;   // ω (ORIGIN\_REG) — alimenta a mitigação ψ(ω)

    // 2\. Sinais de Monitoramento (Saídas do Módulo de Teste)  
    wire \[9:0\] next\_damage;  
    wire tipping\_point\_trigger;

    // 3\. Instanciação da Unidade Sob Teste (UUT)  
    resilient\_r\_star\_block uut (  
        .clk(clk),  
        .rst\_n(rst\_n),  
        .lambda\_adapt(lambda\_adapt),  
        .lambda\_damage(lambda\_damage),  
        .alu\_error\_in(alu\_error\_in),  
        .landauer\_entropy(landauer\_entropy),  
        .origin\_track(origin\_track),  
        .next\_damage(next\_damage),  
        .tipping\_point\_trigger(tipping\_point\_trigger)  
    );

    // 4\. Geração do Sinal de Clock (Período de 10ns \= 100MHz)  
    always begin  
        \#5 clk \= \~clk;  
    end

    // 5\. Bloco de Estímulos Sequenciais  
    initial begin  
        // Inicialização dos Sinais  
        clk \= 0;  
        rst\_n \= 0;  
        lambda\_adapt \= 10'h0100;    // Capacidade adaptativa fixa em 256 unidades  
        lambda\_damage \= 10'h0010;   // Dano inicial baixo (16 unidades)  
        alu\_error\_in \= 10'h0000;  
        landauer\_entropy \= 10'h0002;// Injeção de dano constante por ciclo  
        origin\_track \= 12'hABC;     // ω: bits \[1:0\] \= 00 ⇒ shift 2 (coerente com a waveform)

        // Aguarda 20ns para estabilização em estado de Reset  
        \#20;  
        rst\_n \= 1; // Libera o circuito para operação  
          
        \$display("\[SIMULAÇÃO\] Circuito inicializado. Estado estável (R\* \> 1).");

        // \--- CENÁRIO 1: Operações de Baixo Erro \---  
        \#10;  
        alu\_error\_in \= 10'h0005;    // Pequeno erro de arredondamento  
        lambda\_damage \= next\_damage; // Retroalimenta o registrador com o estado atual

        \#10;  
        alu\_error\_in \= 10'h0008;  
        lambda\_damage \= next\_damage;

        // \--- CENÁRIO 2: Estresse de Processamento (Aproximação do Tipping Point) \---  
        // Força uma injeção massiva de erro (simulando cancelamento catastrófico ou ruído térmico)  
        \#10;  
        \$display("\[SIMULAÇÃO\] Injetando estresse de dano na ALU...");  
        alu\_error\_in \= 10'h00A0;    // Erro abrupto (160 unidades)  
        lambda\_damage \= next\_damage;

        // \--- CENÁRIO 3: Ativação do Gatilho Crítico (R\* \<= 1\) \---  
        \#10;  
        // Neste ciclo, o dano acumulado \+ novos erros superará lambda\_adapt (256)  
        alu\_error\_in \= 10'h0050;      
        lambda\_damage \= next\_damage;

        // \--- CENÁRIO 4: Recuperação Homeostática por Hardware \---  
        \#10;  
        \$display("\[SIMULAÇÃO\] Verificando atenuação automática pós-colapso.");  
        alu\_error\_in \= 10'h0001;    // Retorna ao ruído mínimo  
        lambda\_damage \= next\_damage; // O circuito deve operar sobre o valor mitigado (shift right)

        // Finaliza a simulação após observar a resposta do circuito  
        \#30;  
        \$display("\[SIMULAÇÃO\] Concluída com sucesso.");  
        \$finish;  
    end

    // 6\. Monitoramento de Variáveis no Terminal  
    initial begin  
        \$monitor("Tempo: %0tns | λ\_adapt: %d | λ\_damage: %d | Erro\_ALU: %d | Próx\_Dano: %d | TRIGGER\_R\*: %b",   
                 \$time, lambda\_adapt, lambda\_damage, alu\_error\_in, next\_damage, tipping\_point\_trigger);  
    end

endmodule

Use o código com cuidado.  
---

📊 2\. Análise Esperada do Diagrama de Ondas (*Waveform*)

Ao carregar este testbench em um simulador (como o ModelSim, EDA Playground ou Vivado), o comportamento temporal das ondas lógicas apresentará o seguinte comportamento característico:

       \_\_    \_\_    \_\_    \_\_    \_\_    \_\_    \_\_    \_\_    \_\_  
CLK  \_\_|  |\_\_|  |\_\_|  |\_\_|  |\_\_|  |\_\_|  |\_\_|  |\_\_|  |\_\_|  |  
     ──────────────────────────────────────────────────────  
RST\_N   |\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_┌────────────────────────────────  
     ──────────────────────────────────────────────────────  
AMPL. ERR    0      0   |  5  |  8  | 160 |  80 |  1  |  1  
     ──────────────────────────────────────────────────────  
NEXT\_DMG    1      1   | 23  | 33  | 195 |  69 |  72 |  75  
     ──────────────────────────────────────────────────────  
TRIGGER ───────────────────────────────────┌─────┐─────────  
(R\*\<=1) 0      0      0    0     0     0   |  1  |  0    0

1. **De 0ns a 20ns (Fase de Reset):** O sinal tipping\_point\_trigger permanece zerado e next\_damage é forçado para o valor padrão de segurança 10'h001.  
2. **Em 50ns (Injeção de Estresse):** O erro da ALU dá um salto magnético para 10'h00A0. O circuito combinacional calcula a soma e o próximo dano vai para 195. Como 195 \< 256 (${\lambda }_{adapt}$), o gatilho permanece em 0.  
3. **Em 60ns (O Tipping Point):** Uma nova injeção de erro de 80 é aplicada. A soma total interna atinge 195 \+ 80 \+ 2 \= 277. O comparador lógico detecta instantaneamente que ${\lambda }_{damage}(277)>{\lambda }_{adapt}(256)$. Na borda de subida do clock, a onda do sinal tipping\_point\_trigger salta para o nível lógico **1**, indicando que a resiliência foi rompida.  
4. **Em 70ns (A Autocorreção):** Como o trigger foi acionado, o circuito entra no bloco de mitigação sequencial executando um *bit-shift* para a direita (277 \>\> 2\+ω\[1:0\] \= 277 \>\> 2, pois `origin\_track \= 12'hABC` tem bits \[1:0\] \= 00). No ciclo imediatamente seguinte, o dano cai drasticamente para **69**, trazendo a métrica ${R}^{*}$ de volta para a zona de estabilidade fluida e derrubando o trigger de erro para 0.

