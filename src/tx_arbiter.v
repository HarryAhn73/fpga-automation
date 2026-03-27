//============================================================================
// tx_arbiter.v
// TX 중재기: ARP와 ICMP 송신 채널을 MAC TX로 중재
//
// 고정 우선순위: ARP > ICMP
// 현재 진행 중인 프레임은 완료까지 유지 (선점 없음)
// FSM: IDLE → ARP_FWD → ICMP_FWD
//
// [R4 수정] 출력을 레지스터로 변경 (조합 MUX → 순차 MUX)
// - 조합 MUX가 바이트 중복/시프트를 유발하는 문제 수정
// - ready 신호는 상태 + tx_ready의 AND로 생성 (변경 없음)
//============================================================================

`timescale 1ns / 1ps

module tx_arbiter (
    input  wire       clk,
    input  wire       rst,

    // ARP TX 입력 (우선순위 높음)
    input  wire [7:0] arp_tx_data,
    input  wire       arp_tx_valid,
    input  wire       arp_tx_sof,
    input  wire       arp_tx_eof,
    output wire       arp_tx_ready,

    // ICMP TX 입력 (우선순위 낮음)
    input  wire [7:0] icmp_tx_data,
    input  wire       icmp_tx_valid,
    input  wire       icmp_tx_sof,
    input  wire       icmp_tx_eof,
    output wire       icmp_tx_ready,

    // MAC TX 출력
    output reg  [7:0] tx_data,
    output reg        tx_valid,
    output reg        tx_sof,
    output reg        tx_eof,
    input  wire       tx_ready
);

    //------------------------------------------------------------------------
    // FSM 상태 정의
    //------------------------------------------------------------------------
    localparam [1:0] S_IDLE     = 2'd0;
    localparam [1:0] S_ARP_FWD  = 2'd1;
    localparam [1:0] S_ICMP_FWD = 2'd2;

    reg [1:0] state;

    //------------------------------------------------------------------------
    // ready 신호: 현재 선택된 채널에만 tx_ready 전달
    //------------------------------------------------------------------------
    assign arp_tx_ready  = (state == S_ARP_FWD)  ? tx_ready : 1'b0;
    assign icmp_tx_ready = (state == S_ICMP_FWD) ? tx_ready : 1'b0;

    //------------------------------------------------------------------------
    // FSM 상태 전이 + 레지스터 출력 멀티플렉서
    //------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            state    <= S_IDLE;
            tx_data  <= 8'd0;
            tx_valid <= 1'b0;
            tx_sof   <= 1'b0;
            tx_eof   <= 1'b0;
        end else begin
            case (state)
                S_IDLE: begin
                    tx_valid <= 1'b0;
                    tx_sof   <= 1'b0;
                    tx_eof   <= 1'b0;

                    if (arp_tx_valid) begin
                        state    <= S_ARP_FWD;
                        // 첫 바이트를 즉시 래치 (1사이클 지연 보상)
                        tx_data  <= arp_tx_data;
                        tx_valid <= arp_tx_valid;
                        tx_sof   <= arp_tx_sof;
                        tx_eof   <= arp_tx_eof;
                    end else if (icmp_tx_valid) begin
                        state    <= S_ICMP_FWD;
                        tx_data  <= icmp_tx_data;
                        tx_valid <= icmp_tx_valid;
                        tx_sof   <= icmp_tx_sof;
                        tx_eof   <= icmp_tx_eof;
                    end
                end

                S_ARP_FWD: begin
                    // ready=1일 때만 새 데이터 래치 (백프레셔 준수)
                    if (tx_ready) begin
                        tx_data  <= arp_tx_data;
                        tx_valid <= arp_tx_valid;
                        tx_sof   <= arp_tx_sof;
                        tx_eof   <= arp_tx_eof;
                    end

                    // 프레임 완료
                    if (arp_tx_eof && arp_tx_valid && tx_ready)
                        state <= S_IDLE;
                end

                S_ICMP_FWD: begin
                    if (tx_ready) begin
                        tx_data  <= icmp_tx_data;
                        tx_valid <= icmp_tx_valid;
                        tx_sof   <= icmp_tx_sof;
                        tx_eof   <= icmp_tx_eof;
                    end

                    if (icmp_tx_eof && icmp_tx_valid && tx_ready)
                        state <= S_IDLE;
                end

                default: begin
                    state    <= S_IDLE;
                    tx_valid <= 1'b0;
                end
            endcase
        end
    end

endmodule
