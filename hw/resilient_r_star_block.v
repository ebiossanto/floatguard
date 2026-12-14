// ═══════════════════════════════════════════════════════════════════════════
//  resilient_r_star_block — RPU (Unidade de Co-processamento de Resiliência)
//  Verifica R* ≤ 1 SEM divisor:  λ_adapt ≤ λ_damage  ⟺  R* ≤ 1
//
//  Mapa de 64 bits (idêntico à Seção 1 do documento):
//    A_REG[31:0] payload · ORIGIN_REG[43:32] ω · DAMAGE[53:44] · ADAPT[63:54]
//
//  Correções sobre o original do documento:
//    · larguras 16 → 10 bits (batem com o mapa de 64 bits)
//    · adicionado origin_track (12 bits) — o original descartava o ORIGIN_REG
//    · saturação do acumulador em 1023 (sem ela, wrap-around enganaria o gatilho)
//    · ψ(ω) modula a profundidade do shift: >> (2 + ω[1:0])
// ═══════════════════════════════════════════════════════════════════════════
module resilient_r_star_block (
    input  wire        clk,               // Clock do sistema
    input  wire        rst_n,             // Reset ativo em nível baixo
    input  wire [9:0]  lambda_adapt,      // λ_adapt  — ADAPT_REG  [63:54]
    input  wire [9:0]  lambda_damage,     // λ_damage — DAMAGE_REG [53:44]
    input  wire [9:0]  alu_error_in,      // E_R: erro da ALU (arredondamento)
    input  wire [9:0]  landauer_entropy,  // injeção de degradação (nome mantido por
                                          // compatibilidade com o testbench)
    input  wire [11:0] origin_track,      // ω — ORIGIN_REG [43:32]
    output reg  [9:0]  next_damage,       // próximo estado do dano
    output reg         tipping_point_trigger // 1 = R* ≤ 1 (interrupção)
);

    // 12 bits acomodam 3×1023 sem overflow
    wire [11:0] internal_damage_sum;
    wire [9:0]  damage_saturated;
    wire        is_critical;

    // ── Camada combinacional: somador de dano (λ_damage + E_R + injeção) ────
    assign internal_damage_sum = {2'b0, lambda_damage}
                               + {2'b0, alu_error_in}
                               + {2'b0, landauer_entropy};

    // Saturação: sem ela, o wrap de 10 bits faria o comparador errar o gatilho
    assign damage_saturated = (internal_damage_sum > 12'd1023)
                            ? 10'h3FF : internal_damage_sum[9:0];

    // ── Comparador de limiar: substitui a divisão de R* ─────────────────────
    assign is_critical = (lambda_adapt <= damage_saturated) ? 1'b1 : 1'b0;

    // ── Camada sequencial: registradores na borda de subida ─────────────────
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            next_damage           <= 10'h001;   // dano mínimo (evita /0)
            tipping_point_trigger <= 1'b0;
        end else begin
            if (is_critical) begin
                tipping_point_trigger <= 1'b1;
                // Mitigação homeostática ψ(ω): o resíduo modula o shift
                // ω[1:0] ∈ {0,1,2,3} → ψ ∈ {1/4, 1/8, 1/16, 1/32}
                // Nota: o RTL é aditivo (sem Φ), então ψ < 1 já garante
                // contração; em software, a mitigação RECALCULA o payload
                // via T(exact) (ver mitigar_colapso em src/FloatGuard.jl)
                next_damage <= damage_saturated >> (2 + origin_track[1:0]);
            end else begin
                tipping_point_trigger <= 1'b0;
                next_damage <= damage_saturated;
            end
        end
    end

endmodule
