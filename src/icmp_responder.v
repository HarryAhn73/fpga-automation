//============================================================================
// icmp_responder.v
// ICMP Echo Request → Echo Reply 변환 모듈
//
// 수신된 전체 Ethernet 프레임을 BRAM에 저장한 뒤,
// IP/ICMP 헤더를 파싱·검증하고, 유효한 Echo Request이면
// MAC/IP 스왑, IP 체크섬 재계산, ICMP 체크섬 증분 업데이트 후
// Reply를 바이트 단위로 송신한다.
//
// 프레임 오프셋 맵 (Ethernet + IPv4 + ICMP):
//   [0:5]   Dst MAC          [6:11]  Src MAC
//   [12:13] EtherType(0x0800)
//   [14]    IP Ver+IHL       [15]    DSCP/ECN
//   [16:17] Total Length     [18:19] Identification
//   [20:21] Flags+FragOff    [22]    TTL
//   [23]    Protocol(0x01)   [24:25] IP Checksum
//   [26:29] Src IP           [30:33] Dst IP
//   [34]    ICMP Type(0x08)  [35]    ICMP Code
//   [36:37] ICMP Checksum    [38:39] Identifier
//   [40:41] Sequence         [42:..] Payload
//============================================================================
`timescale 1ns / 1ps

module icmp_responder (
    input        clk,
    input        rst,
    // ICMP 수신 (파서에서 전달)
    input  [7:0] icmp_rx_data,
    input        icmp_rx_valid,
    input        icmp_rx_sof,
    input        icmp_rx_eof,
    // ICMP 송신 (TX 아비터로 전달)
    output reg [7:0] icmp_tx_data,
    output reg       icmp_tx_valid,
    output reg       icmp_tx_sof,
    output reg       icmp_tx_eof,
    input            icmp_tx_ready,
    // 설정
    input [47:0] local_mac,
    input [31:0] local_ip
);

    // =========================================================================
    // 상수
    // =========================================================================
    localparam MAX_FRAME = 1518;   // 최대 Ethernet 프레임 크기
    localparam BRAM_AW   = 11;     // 2048 엔트리 (2^11)

    // FSM 상태
    localparam S_IDLE    = 3'd0;
    localparam S_RECV    = 3'd1;
    localparam S_CHECK   = 3'd2;
    localparam S_CALC_CS = 3'd3;   // IP 체크섬 계산
    localparam S_UPDATE  = 3'd4;   // 헤더 필드 갱신
    localparam S_SEND    = 3'd5;
    localparam S_DONE    = 3'd6;

    reg [2:0] state;

    // =========================================================================
    // 듀얼 포트 BRAM (수신/송신 공유, 동일 클럭 도메인)
    // =========================================================================
    (* ram_style = "block" *) reg [7:0] pkt_ram [0:2047];

    reg  [BRAM_AW-1:0] wr_addr;
    reg  [BRAM_AW-1:0] rd_addr;
    reg  [7:0]         rd_data;

    // BRAM 읽기 (1사이클 레이턴시)
    always @(posedge clk) begin
        rd_data <= pkt_ram[rd_addr];
    end

    // =========================================================================
    // 수신 카운터 / 프레임 길이
    // =========================================================================
    reg [BRAM_AW-1:0] frame_len;

    // =========================================================================
    // 헤더 필드 레지스터 (파싱 시 추출)
    // =========================================================================
    reg [7:0]  ip_ihl_byte;    // 오프셋 14: Version+IHL
    reg [15:0] ip_total_len;  // 오프셋 16-17: IP Total Length
    reg [15:0] ethertype;
    reg [7:0]  ip_protocol;
    reg [7:0]  icmp_type;
    reg [31:0] src_ip_rx;
    reg [31:0] dst_ip_rx;
    reg [47:0] src_mac_rx;
    reg [47:0] dst_mac_rx;
    reg [15:0] icmp_checksum;

    // IP 헤더 길이 (바이트)
    wire [4:0] ip_ihl = ip_ihl_byte[3:0];  // IHL 필드 (4비트)
    wire [BRAM_AW-1:0] ip_hdr_len = {ip_ihl, 2'b00};  // IHL * 4

    // =========================================================================
    // IP 체크섬 모듈 인스턴스
    // =========================================================================
    reg         cs_init;
    reg         cs_valid;
    reg  [15:0] cs_data;
    wire        cs_done;
    wire [15:0] cs_checksum;

    ip_checksum u_ip_checksum (
        .clk      (clk),
        .rst      (rst),
        .init     (cs_init),
        .valid    (cs_valid),
        .data     (cs_data),
        .done     (cs_done),
        .checksum (cs_checksum)
    );

    // =========================================================================
    // IP 체크섬 계산용 서브 FSM
    // =========================================================================
    reg [4:0] cs_word_cnt;   // IP 헤더 16비트 워드 카운터 (IHL*2, 최대 30)
    reg [4:0] cs_word_max;   // 16비트 워드 수 (IHL*2)
    reg       cs_phase;      // 0: 상위 바이트 읽기, 1: 하위 바이트 읽기 + valid
    reg [7:0] cs_hi_byte;
    reg [BRAM_AW-1:0] cs_rd_addr;

    // =========================================================================
    // ICMP 체크섬 증분 업데이트 (조합논리)
    // =========================================================================
    wire [16:0] icmp_cs_tmp = {1'b0, ~icmp_checksum} + {1'b0, ~16'h0800};
    wire [15:0] icmp_cs_new = ~(icmp_cs_tmp[15:0] + {15'b0, icmp_cs_tmp[16]});
    reg [15:0] new_icmp_checksum;

    // =========================================================================
    // 수신 시 바이트 위치별 필드 추출
    // =========================================================================
    always @(posedge clk) begin
        if (state == S_RECV && icmp_rx_valid) begin
            case (wr_addr)
                // Dst MAC
                11'd0:  dst_mac_rx[47:40] <= icmp_rx_data;
                11'd1:  dst_mac_rx[39:32] <= icmp_rx_data;
                11'd2:  dst_mac_rx[31:24] <= icmp_rx_data;
                11'd3:  dst_mac_rx[23:16] <= icmp_rx_data;
                11'd4:  dst_mac_rx[15:8]  <= icmp_rx_data;
                11'd5:  dst_mac_rx[7:0]   <= icmp_rx_data;
                // Src MAC
                11'd6:  src_mac_rx[47:40] <= icmp_rx_data;
                11'd7:  src_mac_rx[39:32] <= icmp_rx_data;
                11'd8:  src_mac_rx[31:24] <= icmp_rx_data;
                11'd9:  src_mac_rx[23:16] <= icmp_rx_data;
                11'd10: src_mac_rx[15:8]  <= icmp_rx_data;
                11'd11: src_mac_rx[7:0]   <= icmp_rx_data;
                // EtherType
                11'd12: ethertype[15:8]   <= icmp_rx_data;
                11'd13: ethertype[7:0]    <= icmp_rx_data;
                // IP Version + IHL
                11'd14: ip_ihl_byte        <= icmp_rx_data;
                11'd16: ip_total_len[15:8] <= icmp_rx_data;
                11'd17: ip_total_len[7:0]  <= icmp_rx_data;
                // IP Protocol
                11'd23: ip_protocol       <= icmp_rx_data;
                // Src IP
                11'd26: src_ip_rx[31:24]  <= icmp_rx_data;
                11'd27: src_ip_rx[23:16]  <= icmp_rx_data;
                11'd28: src_ip_rx[15:8]   <= icmp_rx_data;
                11'd29: src_ip_rx[7:0]    <= icmp_rx_data;
                // Dst IP
                11'd30: dst_ip_rx[31:24]  <= icmp_rx_data;
                11'd31: dst_ip_rx[23:16]  <= icmp_rx_data;
                11'd32: dst_ip_rx[15:8]   <= icmp_rx_data;
                11'd33: dst_ip_rx[7:0]    <= icmp_rx_data;
                // ICMP Type
                11'd34: icmp_type         <= icmp_rx_data;
                // ICMP Checksum
                11'd36: icmp_checksum[15:8] <= icmp_rx_data;
                11'd37: icmp_checksum[7:0]  <= icmp_rx_data;
                default: ;
            endcase
        end
    end

    // =========================================================================
    // 유효성 검사
    // =========================================================================
    wire valid_icmp = (ethertype   == 16'h0800) &&
                      (ip_protocol == 8'h01)    &&
                      (icmp_type   == 8'h08)    &&
                      (dst_ip_rx   == local_ip) &&
                      (frame_len   >= 11'd42);  // 최소 ICMP 프레임

    // =========================================================================
    // 메인 FSM
    // =========================================================================
    reg rd_valid_pipe;  // BRAM 읽기 레이턴시 보상

    always @(posedge clk) begin
        if (rst) begin
            state          <= S_IDLE;
            wr_addr        <= {BRAM_AW{1'b0}};
            rd_addr        <= {BRAM_AW{1'b0}};
            frame_len      <= {BRAM_AW{1'b0}};
            icmp_tx_data   <= 8'd0;
            icmp_tx_valid  <= 1'b0;
            icmp_tx_sof    <= 1'b0;
            icmp_tx_eof    <= 1'b0;
            cs_init        <= 1'b0;
            cs_valid       <= 1'b0;
            cs_data        <= 16'd0;
            cs_word_cnt    <= 5'd0;
            cs_word_max    <= 5'd0;
            cs_phase       <= 1'b0;
            cs_rd_addr     <= {BRAM_AW{1'b0}};
            rd_valid_pipe  <= 1'b0;
            new_icmp_checksum <= 16'd0;
        end else begin
            // 기본값: 1사이클 펄스 초기화
            cs_init <= 1'b0;

            case (state)
                // ---------------------------------------------------------
                // 대기
                // ---------------------------------------------------------
                S_IDLE: begin
                    icmp_tx_valid <= 1'b0;
                    icmp_tx_sof   <= 1'b0;
                    icmp_tx_eof   <= 1'b0;
                    wr_addr       <= {BRAM_AW{1'b0}};

                    if (icmp_rx_valid && icmp_rx_sof) begin
                        pkt_ram[0] <= icmp_rx_data;
                        wr_addr    <= {{(BRAM_AW-1){1'b0}}, 1'b1};
                        state      <= S_RECV;
                    end
                end

                // ---------------------------------------------------------
                // 수신: 프레임을 BRAM에 저장
                // ---------------------------------------------------------
                S_RECV: begin
                    if (icmp_rx_valid) begin
                        if (wr_addr < MAX_FRAME[BRAM_AW-1:0])
                            pkt_ram[wr_addr] <= icmp_rx_data;
                        wr_addr <= wr_addr + {{(BRAM_AW-1){1'b0}}, 1'b1};

                        if (icmp_rx_eof) begin
                            frame_len <= wr_addr + {{(BRAM_AW-1){1'b0}}, 1'b1};
                            state     <= S_CHECK;
                        end
                    end
                end

                // ---------------------------------------------------------
                // 유효성 검사
                // ---------------------------------------------------------
                S_CHECK: begin
                    if (valid_icmp) begin
                        // MAC 스왑: BRAM에 직접 기록
                        // Dst MAC = 요청자의 Src MAC (이미 src_mac_rx에 저장됨)
                        pkt_ram[0]  <= src_mac_rx[47:40];
                        pkt_ram[1]  <= src_mac_rx[39:32];
                        pkt_ram[2]  <= src_mac_rx[31:24];
                        pkt_ram[3]  <= src_mac_rx[23:16];
                        pkt_ram[4]  <= src_mac_rx[15:8];
                        pkt_ram[5]  <= src_mac_rx[7:0];
                        // Src MAC = local_mac
                        pkt_ram[6]  <= local_mac[47:40];
                        pkt_ram[7]  <= local_mac[39:32];
                        pkt_ram[8]  <= local_mac[31:24];
                        pkt_ram[9]  <= local_mac[23:16];
                        pkt_ram[10] <= local_mac[15:8];
                        pkt_ram[11] <= local_mac[7:0];

                        // TTL = 128
                        pkt_ram[22] <= 8'd128;

                        // IP Src/Dst 스왑
                        pkt_ram[26] <= dst_ip_rx[31:24];
                        pkt_ram[27] <= dst_ip_rx[23:16];
                        pkt_ram[28] <= dst_ip_rx[15:8];
                        pkt_ram[29] <= dst_ip_rx[7:0];
                        pkt_ram[30] <= src_ip_rx[31:24];
                        pkt_ram[31] <= src_ip_rx[23:16];
                        pkt_ram[32] <= src_ip_rx[15:8];
                        pkt_ram[33] <= src_ip_rx[7:0];

                        // ICMP Type = 0 (Echo Reply)
                        pkt_ram[34] <= 8'h00;

                        // ICMP 체크섬 증분 업데이트 (RFC 1624)
                        // icmp_cs_new는 조합논리 wire → 같은 사이클에서 즉시 유효
                        new_icmp_checksum <= icmp_cs_new;

                        // IP 체크섬: src/dst IP 스왑은 합 불변 → 원본 체크섬 유지
                        // (TTL=128 동일, 재계산 불필요)

                        // frame_len 보정: 14 (ETH) + IP Total Length
                        frame_len <= ip_total_len[BRAM_AW-1:0] + 11'd14;

                        // ICMP 체크섬 기록 (조합논리 wire 사용 → 즉시 유효)
                        pkt_ram[36] <= icmp_cs_new[15:8];
                        pkt_ram[37] <= icmp_cs_new[7:0];

                        rd_addr       <= {BRAM_AW{1'b0}};
                        rd_valid_pipe <= 1'b0;
                        state <= S_SEND;
                    end else begin
                        state <= S_IDLE;
                    end
                end

                // ---------------------------------------------------------
                // IP 체크섬 재계산
                // BRAM에서 IP 헤더 워드를 읽어 ip_checksum 모듈에 입력
                // 주의: BRAM 읽기 1사이클 레이턴시 고려
                // ---------------------------------------------------------
                S_CALC_CS: begin
                    if (cs_word_cnt < cs_word_max) begin
                        if (!cs_phase) begin
                            // 상위 바이트 읽기 요청
                            rd_addr    <= cs_rd_addr;
                            cs_phase   <= 1'b1;
                            cs_valid   <= 1'b0;
                        end else begin
                            // 상위 바이트 래치 + 하위 바이트 읽기 요청
                            cs_hi_byte <= rd_data;   // 이전 사이클 BRAM 출력
                            rd_addr    <= cs_rd_addr + {{(BRAM_AW-1){1'b0}}, 1'b1};
                            cs_phase   <= 1'b0;
                            cs_rd_addr <= cs_rd_addr + {{(BRAM_AW-2){1'b0}}, 2'b10};
                            // 다음 사이클에서 하위 바이트 유효 → 워드 전송
                            // 파이프라인: 한 사이클 뒤에 valid 어서트
                        end

                        // 이전 사이클 phase=1이었고 지금 phase=0이면
                        // 하위 바이트가 유효 → 워드를 체크섬 모듈에 전달
                        if (cs_phase == 1'b0 && cs_word_cnt > 5'd0) begin
                            cs_data    <= {cs_hi_byte, rd_data};
                            cs_valid   <= 1'b1;
                        end else if (cs_phase == 1'b0 && cs_word_cnt == 5'd0) begin
                            cs_valid <= 1'b0;
                        end

                        // phase 전환 시 word 카운트 증가
                        if (cs_phase) begin
                            cs_word_cnt <= cs_word_cnt + 5'd1;
                        end
                    end else begin
                        // 마지막 워드 전송
                        cs_data  <= {cs_hi_byte, rd_data};
                        cs_valid <= 1'b1;
                        state    <= S_UPDATE;
                    end
                end

                // ---------------------------------------------------------
                // 체크섬 완료 대기 → BRAM 갱신
                // ---------------------------------------------------------
                S_UPDATE: begin
                    cs_valid <= 1'b0;

                    if (cs_done) begin
                        // IP 체크섬 기록
                        pkt_ram[24] <= cs_checksum[15:8];
                        pkt_ram[25] <= cs_checksum[7:0];

                        // ICMP 체크섬 기록
                        pkt_ram[36] <= new_icmp_checksum[15:8];
                        pkt_ram[37] <= new_icmp_checksum[7:0];

                        // 송신 준비
                        rd_addr       <= {BRAM_AW{1'b0}};
                        rd_valid_pipe <= 1'b0;
                        state         <= S_SEND;
                    end
                end

                // ---------------------------------------------------------
                // Reply 송신 (BRAM → TX, 1사이클 읽기 레이턴시 보상)
                // AXI-Stream 규약: TVALID는 TREADY에 의존하지 않음
                // ---------------------------------------------------------
                S_SEND: begin
                    if (!rd_valid_pipe) begin
                        // 첫 읽기 요청 (BRAM 레이턴시 보상, 아직 데이터 없음)
                        rd_addr       <= {{(BRAM_AW-1){1'b0}}, 1'b1};
                        rd_valid_pipe <= 1'b1;
                        icmp_tx_valid <= 1'b0;
                    end else begin
                        // valid/data/sof/eof를 ready와 무관하게 어서트
                        icmp_tx_data  <= rd_data;
                        icmp_tx_valid <= 1'b1;
                        icmp_tx_sof   <= (rd_addr == {{(BRAM_AW-1){1'b0}}, 1'b1});
                        icmp_tx_eof   <= (rd_addr == frame_len);

                        // ready=1일 때만 다음 바이트로 진행
                        if (icmp_tx_ready) begin
                            if (rd_addr == frame_len) begin
                                state <= S_DONE;
                            end else begin
                                rd_addr <= rd_addr + {{(BRAM_AW-1){1'b0}}, 1'b1};
                            end
                        end
                        // ready=0이면 현재 바이트 유지 (stall)
                    end
                end

                // ---------------------------------------------------------
                // 완료
                // ---------------------------------------------------------
                S_DONE: begin
                    icmp_tx_valid <= 1'b0;
                    icmp_tx_sof   <= 1'b0;
                    icmp_tx_eof   <= 1'b0;
                    state         <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
