//============================================================================
// eth_mac_rx.v
// 이더넷 MAC 수신 모듈
// FSM: IDLE → PREAMBLE → SFD → PAYLOAD → CHECK_FCS
// Preamble/SFD 제거, FCS 검증, 페이로드 바이트 출력
//============================================================================

`timescale 1ns / 1ps

module eth_mac_rx (
    input  wire        gmii_rx_clk,     // GMII RX 클럭
    input  wire        rst,             // 동기 리셋 (Active High)

    // GMII RX 인터페이스
    input  wire [7:0]  gmii_rxd,        // GMII RX 데이터
    input  wire        gmii_rx_dv,      // GMII RX Data Valid
    input  wire        gmii_rx_er,      // GMII RX Error

    // MAC RX 출력
    output reg  [7:0]  rx_data,         // 수신 프레임 바이트 (Preamble/SFD/FCS 제외)
    output reg         rx_valid,        // 수신 데이터 유효
    output reg         rx_sof,          // Start of Frame (첫 바이트 펄스)
    output reg         rx_eof,          // End of Frame (마지막 바이트 펄스)
    output reg         rx_err           // 프레임 오류 (CRC 불일치)
);

    //------------------------------------------------------------------------
    // 상태 정의
    //------------------------------------------------------------------------
    localparam [2:0] S_IDLE       = 3'd0;
    localparam [2:0] S_PREAMBLE   = 3'd1;
    localparam [2:0] S_SFD        = 3'd2;
    localparam [2:0] S_PAYLOAD    = 3'd3;
    localparam [2:0] S_CHECK_FCS  = 3'd4;

    // 상태 레지스터
    reg [2:0] state;
    reg [2:0] state_next;

    // 프레임 길이 카운터
    reg [15:0] byte_cnt;

    // Preamble 바이트 카운터
    reg [3:0] preamble_cnt;

    // CRC 인터페이스
    reg        crc_init;
    reg        crc_valid;
    reg [7:0]  crc_data;
    wire [31:0] crc_result;
    wire [31:0] crc_next_val;

    // gmii_rx_dv 이전 값 (하강 에지 검출용)
    reg gmii_rx_dv_d;

    // 수신 데이터 지연 (FCS 4바이트 지연 출력을 위해)
    // FCS는 프레임 끝 4바이트이므로, 4바이트 지연 파이프라인 사용
    reg [7:0]  data_pipe [0:3];
    reg [3:0]  pipe_valid;
    reg        payload_active;

    // CRC 매직 잔여값
    // 유효 프레임(data+FCS) 처리 후 crc_reg == 0xDEBB20E3
    // crc_out = ~crc_reg = ~0xDEBB20E3 = 0x2144DF1C
    localparam [31:0] CRC_RESIDUE = 32'h2144DF1C;

    //------------------------------------------------------------------------
    // CRC-32 모듈 인스턴스
    //------------------------------------------------------------------------
    crc32 u_crc32 (
        .clk      (gmii_rx_clk),
        .rst      (rst),
        .init     (crc_init),
        .valid    (crc_valid),
        .data     (crc_data),
        .crc_out  (crc_result),
        .crc_next (crc_next_val)
    );

    //------------------------------------------------------------------------
    // gmii_rx_dv 에지 검출
    //------------------------------------------------------------------------
    always @(posedge gmii_rx_clk) begin
        if (rst)
            gmii_rx_dv_d <= 1'b0;
        else
            gmii_rx_dv_d <= gmii_rx_dv;
    end

    //------------------------------------------------------------------------
    // FSM 순차 로직
    //------------------------------------------------------------------------
    always @(posedge gmii_rx_clk) begin
        if (rst)
            state <= S_IDLE;
        else
            state <= state_next;
    end

    //------------------------------------------------------------------------
    // FSM 조합 로직 (다음 상태 결정)
    //------------------------------------------------------------------------
    always @(*) begin
        state_next = state;
        case (state)
            S_IDLE: begin
                // gmii_rx_dv 상승 에지 감지
                if (gmii_rx_dv && !gmii_rx_dv_d)
                    state_next = S_PREAMBLE;
            end
            S_PREAMBLE: begin
                if (!gmii_rx_dv)
                    state_next = S_IDLE;     // 비정상 종료
                else if (gmii_rxd == 8'hD5)
                    state_next = S_SFD;
            end
            S_SFD: begin
                // SFD 다음 클럭에서 PAYLOAD 시작
                if (!gmii_rx_dv)
                    state_next = S_IDLE;
                else
                    state_next = S_PAYLOAD;
            end
            S_PAYLOAD: begin
                if (!gmii_rx_dv)
                    state_next = S_CHECK_FCS;
            end
            S_CHECK_FCS: begin
                state_next = S_IDLE;
            end
            default: state_next = S_IDLE;
        endcase
    end

    //------------------------------------------------------------------------
    // Preamble 카운터
    //------------------------------------------------------------------------
    always @(posedge gmii_rx_clk) begin
        if (rst) begin
            preamble_cnt <= 4'd0;
        end else begin
            case (state)
                S_IDLE:
                    preamble_cnt <= 4'd0;
                S_PREAMBLE: begin
                    if (gmii_rxd == 8'h55)
                        preamble_cnt <= preamble_cnt + 4'd1;
                end
                default:
                    preamble_cnt <= 4'd0;
            endcase
        end
    end

    //------------------------------------------------------------------------
    // CRC 제어 + 데이터 파이프라인
    //------------------------------------------------------------------------
    always @(posedge gmii_rx_clk) begin
        if (rst) begin
            crc_init     <= 1'b0;
            crc_valid    <= 1'b0;
            crc_data     <= 8'd0;
            byte_cnt     <= 16'd0;
            pipe_valid   <= 4'd0;
            payload_active <= 1'b0;
            data_pipe[0] <= 8'd0;
            data_pipe[1] <= 8'd0;
            data_pipe[2] <= 8'd0;
            data_pipe[3] <= 8'd0;
        end else begin
            // 기본값
            crc_init  <= 1'b0;
            crc_valid <= 1'b0;
            crc_data  <= 8'd0;

            case (state)
                S_IDLE: begin
                    byte_cnt       <= 16'd0;
                    pipe_valid     <= 4'd0;
                    payload_active <= 1'b0;
                end
                S_PREAMBLE: begin
                    // SFD 바이트(0xD5) 검출 시 CRC 초기화
                    // S_SFD보다 1사이클 앞서서 init하여
                    // S_SFD에서 첫 페이로드 바이트를 CRC에 포함
                    if (gmii_rx_dv && gmii_rxd == 8'hD5)
                        crc_init <= 1'b1;
                end
                S_SFD: begin
                    // 첫 페이로드 바이트: CRC + data_pipe 모두 입력
                    if (gmii_rx_dv) begin
                        crc_valid <= 1'b1;
                        crc_data  <= gmii_rxd;
                        // data_pipe에도 추가 (누락 시 프레임 1바이트 밀림)
                        data_pipe[0] <= gmii_rxd;
                        pipe_valid   <= {pipe_valid[2:0], 1'b1};
                        byte_cnt     <= byte_cnt + 16'd1;
                    end
                end
                S_PAYLOAD: begin
                    if (gmii_rx_dv) begin
                        // CRC 계산에 현재 바이트 포함
                        crc_valid <= 1'b1;
                        crc_data  <= gmii_rxd;
                        byte_cnt  <= byte_cnt + 16'd1;

                        // 4바이트 지연 파이프라인 (FCS 제거용)
                        data_pipe[0] <= gmii_rxd;
                        data_pipe[1] <= data_pipe[0];
                        data_pipe[2] <= data_pipe[1];
                        data_pipe[3] <= data_pipe[2];

                        // 파이프라인 유효 비트 시프트
                        pipe_valid <= {pipe_valid[2:0], 1'b1};

                        if (pipe_valid[3])
                            payload_active <= 1'b1;
                    end
                end
                default: begin
                    crc_valid      <= 1'b0;
                    payload_active <= 1'b0;
                end
            endcase
        end
    end

    //------------------------------------------------------------------------
    // 출력 로직
    //------------------------------------------------------------------------
    always @(posedge gmii_rx_clk) begin
        if (rst) begin
            rx_data  <= 8'd0;
            rx_valid <= 1'b0;
            rx_sof   <= 1'b0;
            rx_eof   <= 1'b0;
            rx_err   <= 1'b0;
        end else begin
            // 기본값: 펄스 신호 클리어
            rx_valid <= 1'b0;
            rx_sof   <= 1'b0;
            rx_eof   <= 1'b0;
            rx_err   <= 1'b0;

            case (state)
                S_PAYLOAD: begin
                    // 파이프라인 4바이트 이후부터 출력 (FCS 제외)
                    if (pipe_valid[3] && gmii_rx_dv) begin
                        rx_data  <= data_pipe[3];
                        rx_valid <= 1'b1;
                        // 첫 출력 바이트에서 SOF 펄스
                        if (!payload_active)
                            rx_sof <= 1'b1;
                    end
                end
                S_CHECK_FCS: begin
                    // CRC 잔여값 검증
                    // 수신 측에서 FCS까지 포함하여 CRC를 계산하면
                    // 정상 프레임은 매직 잔여값이 나옴
                    if (crc_result == CRC_RESIDUE) begin
                        // FCS 정상 → EOF만 어서트 (데이터 출력 없음)
                        // rx_valid=0으로 추가 바이트 출력 방지
                        rx_eof <= 1'b1;
                    end else begin
                        // FCS 오류
                        rx_err <= 1'b1;
                    end
                end
                default: ;
            endcase
        end
    end

endmodule
