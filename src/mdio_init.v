//============================================================================
// mdio_init.v
// PHY 초기 설정 모듈 (KSZ9031RNX)
//
// MDIO 프로토콜로 PHY 레지스터를 순차 기록하여 초기화 수행.
// MDC 클럭: 125MHz / 50 = 2.5MHz
// 초기화 완료 후 init_done 어서트, MDIO 버스 해제(High-Z).
//============================================================================

`timescale 1ns / 1ps

module mdio_init (
    input  wire clk,            // 125MHz 시스템 클럭
    input  wire rst,
    output reg  mdc,            // MDIO 클럭 (2.5MHz)
    inout  wire mdio,           // MDIO 양방향 데이터
    output reg  init_done       // 초기화 완료 신호
);

    //------------------------------------------------------------------------
    // 상수 정의
    //------------------------------------------------------------------------
    localparam PHY_ADDR = 5'b00001;         // PHY 주소 (AX7103 기본)
    localparam MDC_DIV  = 6'd24;            // 분주 반주기: 125MHz/(2*2.5MHz)-1 = 24

    // MDIO 프레임 구성 (쓰기)
    // Preamble(32) + ST(2) + OP(2) + PHYAD(5) + REGAD(5) + TA(2) + DATA(16) = 64비트
    localparam FRAME_LEN = 7'd64;

    // 초기화 명령 수 (8개)
    localparam CMD_COUNT = 4'd8;

    // 명령 간 대기 사이클 (MDC 기준, ~20 MDC 클럭)
    localparam WAIT_CYCLES = 8'd20;

    //------------------------------------------------------------------------
    // FSM 상태 정의
    //------------------------------------------------------------------------
    localparam [2:0] S_IDLE       = 3'd0;   // 대기 (리셋 후 시작)
    localparam [2:0] S_PREAMBLE   = 3'd1;   // 프리앰블 전송 (32비트 1)
    localparam [2:0] S_WRITE_FRAME= 3'd2;   // 프레임 본체 전송 (32비트)
    localparam [2:0] S_WAIT       = 3'd3;   // 명령 간 대기
    localparam [2:0] S_NEXT_CMD   = 3'd4;   // 다음 명령 준비
    localparam [2:0] S_DONE       = 3'd5;   // 초기화 완료

    reg [2:0] state;

    //------------------------------------------------------------------------
    // MDC 분주 카운터
    //------------------------------------------------------------------------
    reg [5:0] mdc_cnt;
    reg       mdc_rising;       // MDC 상승 에지 시점

    always @(posedge clk) begin
        if (rst) begin
            mdc_cnt    <= 6'd0;
            mdc        <= 1'b0;
            mdc_rising <= 1'b0;
        end else begin
            mdc_rising <= 1'b0;
            if (mdc_cnt == MDC_DIV) begin
                mdc_cnt <= 6'd0;
                mdc     <= ~mdc;
                if (!mdc)               // 0→1 전이 = 상승 에지
                    mdc_rising <= 1'b1;
            end else begin
                mdc_cnt <= mdc_cnt + 6'd1;
            end
        end
    end

    //------------------------------------------------------------------------
    // 초기화 명령 테이블
    // 각 엔트리: {REGAD[4:0], DATA[15:0]} = 21비트
    //------------------------------------------------------------------------
    reg [4:0]  cmd_regad;
    reg [15:0] cmd_data;
    reg [3:0]  cmd_idx;         // 현재 명령 인덱스

    always @(*) begin
        case (cmd_idx)
            // 1) Auto-Neg Advertisement: 10/100 광고 제거 (802.3 selector만)
            //    기본값 0x01E1에서 10/100 비트 제거 → 1000BASE-T만 협상
            4'd0: begin cmd_regad = 5'h04; cmd_data = 16'h0001; end
            // 2) 1000BASE-T Control: Advertise 1000BASE-T FD only
            4'd1: begin cmd_regad = 5'h09; cmd_data = 16'h0200; end
            // 3) MMD Access Control: Device Address 2
            4'd2: begin cmd_regad = 5'h0D; cmd_data = 16'h0002; end
            // 4) MMD Access Data: Clock pad skew 레지스터 주소
            4'd3: begin cmd_regad = 5'h0E; cmd_data = 16'h0008; end
            // 5) MMD Access Control: Data, no post-increment
            4'd4: begin cmd_regad = 5'h0D; cmd_data = 16'h4002; end
            // 6) MMD Access Data: Clock Pad Skew (기본값 유지)
            //    bits[4:0] = RX_CLK pad skew = 0x0F (기본값)
            //    bits[9:5] = GTX_CLK pad skew = 0x0F (기본값)
            4'd5: begin cmd_regad = 5'h0E; cmd_data = 16'h01EF; end
            // 7) Basic Control: Auto-neg enable + Restart Auto-neg
            //    bit[12]=1 (auto-neg), bit[9]=1 (restart), bit[8]=1 (FD), bit[6]=1 (1000M)
            //    소프트 리셋(bit15) 사용 안 함 — 이전 레지스터 설정 보존
            4'd6: begin cmd_regad = 5'h00; cmd_data = 16'h1340; end
            // 8) 추가 대기 후 Basic Control 재확인 (restart bit 자동 클리어)
            4'd7: begin cmd_regad = 5'h00; cmd_data = 16'h1140; end
            default: begin cmd_regad = 5'h00; cmd_data = 16'h0000; end
        endcase
    end

    //------------------------------------------------------------------------
    // MDIO 프레임 비트 시리얼라이저
    // 프레임 구조 (MSB first):
    //   Preamble : 32비트 '1'
    //   ST       : 2비트 '01'
    //   OP       : 2비트 '01' (Write)
    //   PHYAD    : 5비트
    //   REGAD    : 5비트
    //   TA       : 2비트 '10'
    //   DATA     : 16비트
    //------------------------------------------------------------------------
    reg [31:0] frame_sr;        // 프레임 본체 시프트 레지스터 (ST~DATA)
    reg [6:0]  bit_cnt;         // 비트 카운터
    reg        mdio_out;        // MDIO 출력 데이터
    reg        mdio_oe;         // MDIO 출력 인에이블 (1=drive, 0=High-Z)

    // MDIO 삼상 버퍼
    assign mdio = mdio_oe ? mdio_out : 1'bz;

    // 프레임 본체 조립 (32비트: ST+OP+PHYAD+REGAD+TA+DATA)
    wire [31:0] frame_body;
    assign frame_body = {
        2'b01,              // ST (Start of Frame)
        2'b01,              // OP (Write)
        PHY_ADDR,           // PHYAD (5비트)
        cmd_regad,          // REGAD (5비트)
        2'b10,              // TA (Turnaround)
        cmd_data            // DATA (16비트)
    };

    //------------------------------------------------------------------------
    // 대기 카운터
    //------------------------------------------------------------------------
    reg [7:0] wait_cnt;

    //------------------------------------------------------------------------
    // 메인 FSM
    //------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            state     <= S_IDLE;
            cmd_idx   <= 4'd0;
            bit_cnt   <= 7'd0;
            frame_sr  <= 32'd0;
            mdio_out  <= 1'b1;
            mdio_oe   <= 1'b0;
            wait_cnt  <= 8'd0;
            init_done <= 1'b0;
        end else if (mdc_rising) begin
            // MDC 상승 에지마다 1비트 처리
            case (state)
                //------------------------------------------------------------
                // IDLE: 초기화 시작
                //------------------------------------------------------------
                S_IDLE: begin
                    if (!init_done) begin
                        state   <= S_PREAMBLE;
                        bit_cnt <= 7'd0;
                        mdio_oe <= 1'b1;
                        mdio_out <= 1'b1;
                    end
                end

                //------------------------------------------------------------
                // PREAMBLE: 32비트 '1' 전송
                //------------------------------------------------------------
                S_PREAMBLE: begin
                    mdio_oe  <= 1'b1;
                    mdio_out <= 1'b1;

                    if (bit_cnt == 7'd31) begin
                        // 프리앰블 완료, 프레임 본체 로드
                        state    <= S_WRITE_FRAME;
                        bit_cnt  <= 7'd0;
                        frame_sr <= frame_body;
                    end else begin
                        bit_cnt <= bit_cnt + 7'd1;
                    end
                end

                //------------------------------------------------------------
                // WRITE_FRAME: 프레임 본체 32비트 전송 (MSB first)
                //------------------------------------------------------------
                S_WRITE_FRAME: begin
                    mdio_oe  <= 1'b1;
                    mdio_out <= frame_sr[31];       // MSB 출력
                    frame_sr <= {frame_sr[30:0], 1'b0}; // 좌 시프트

                    if (bit_cnt == 7'd31) begin
                        // 프레임 전송 완료
                        state    <= S_WAIT;
                        bit_cnt  <= 7'd0;
                        wait_cnt <= 8'd0;
                        mdio_oe  <= 1'b0;           // 버스 해제
                        mdio_out <= 1'b1;
                    end else begin
                        bit_cnt <= bit_cnt + 7'd1;
                    end
                end

                //------------------------------------------------------------
                // WAIT: 명령 간 대기 (PHY 처리 시간 확보)
                //------------------------------------------------------------
                S_WAIT: begin
                    mdio_oe <= 1'b0;
                    if (wait_cnt == WAIT_CYCLES) begin
                        state <= S_NEXT_CMD;
                    end else begin
                        wait_cnt <= wait_cnt + 8'd1;
                    end
                end

                //------------------------------------------------------------
                // NEXT_CMD: 다음 명령으로 진행 또는 완료
                //------------------------------------------------------------
                S_NEXT_CMD: begin
                    if (cmd_idx == CMD_COUNT - 4'd1) begin
                        // 모든 명령 완료
                        state     <= S_DONE;
                        init_done <= 1'b1;
                        mdio_oe   <= 1'b0;
                    end else begin
                        // 다음 명령
                        cmd_idx <= cmd_idx + 4'd1;
                        state   <= S_PREAMBLE;
                        bit_cnt <= 7'd0;
                        mdio_oe <= 1'b1;
                        mdio_out <= 1'b1;
                    end
                end

                //------------------------------------------------------------
                // DONE: 초기화 완료, MDIO 버스 해제 유지
                //------------------------------------------------------------
                S_DONE: begin
                    mdio_oe   <= 1'b0;
                    init_done <= 1'b1;
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

endmodule
