//============================================================================
// top_ping.v
// AX7103 FPGA ICMP Ping Reply - 탑 모듈
//
// 전체 시스템 통합: 클럭 생성, PHY 초기화, RGMII ↔ GMII 변환,
// Ethernet MAC RX/TX, 패킷 파서, ARP/ICMP 응답기, TX 중재기
//============================================================================

`timescale 1ns / 1ps

module top_ping #(
    parameter [47:0] LOCAL_MAC = 48'h02_00_00_00_00_01,
    parameter [31:0] LOCAL_IP  = 32'hC0_A8_01_0A          // 192.168.1.10
)(
    // 시스템
    input  wire       sys_clk_p,
    input  wire       sys_clk_n,
    input  wire       sys_rst_n,

    // PHY1 RGMII
    output wire       phy_tx_clk,
    output wire [3:0] phy_txd,
    output wire       phy_tx_ctl,
    input  wire       phy_rx_clk,
    input  wire [3:0] phy_rxd,
    input  wire       phy_rx_ctl,

    // PHY1 MDIO
    output wire       phy_mdc,
    inout  wire       phy_mdio,
    output wire       phy_rst_n,

    // LED
    output wire [3:0] led
);

    //========================================================================
    // 내부 신호 선언
    //========================================================================

    // 클럭 및 리셋
    wire clk_125m;                  // 125MHz 메인 클럭
    wire clk_125m_90;               // 125MHz 90도 위상 (RGMII TX 클럭용)
    wire clk_200m;                  // 200MHz (IDELAYCTRL 기준)
    wire mmcm_locked;               // MMCM 잠금 상태
    wire idelay_rdy;                // IDELAYCTRL 준비 완료
    wire tx_rst;                    // TX 도메인 동기 리셋 (Active High)
    wire rx_rst;                    // RX 도메인 동기 리셋 (Active High)

    // GMII 인터페이스 (RGMII ↔ GMII 변환 후)
    wire       gmii_rx_clk;        // GMII RX 클럭
    wire [7:0] gmii_rxd;           // GMII RX 데이터
    wire       gmii_rx_dv;         // GMII RX 데이터 유효
    wire       gmii_rx_er;         // GMII RX 에러
    wire [7:0] gmii_txd;           // GMII TX 데이터
    wire       gmii_tx_en;         // GMII TX 인에이블
    wire       gmii_tx_er;         // GMII TX 에러

    // MAC RX 출력 (rx_clk 도메인)
    wire [7:0] mac_rx_data;        // 수신 프레임 데이터
    wire       mac_rx_valid;       // 수신 데이터 유효
    wire       mac_rx_sof;         // 수신 프레임 시작
    wire       mac_rx_eof;         // 수신 프레임 종료
    wire       mac_rx_err;         // 수신 CRC 에러

    // 패킷 파서 → ARP (tx_clk 도메인, CDC 완료)
    wire [7:0] arp_rx_data;
    wire       arp_rx_valid;
    wire       arp_rx_sof;
    wire       arp_rx_eof;

    // 패킷 파서 → ICMP (tx_clk 도메인, CDC 완료)
    wire [7:0] icmp_rx_data;
    wire       icmp_rx_valid;
    wire       icmp_rx_sof;
    wire       icmp_rx_eof;

    // ARP 응답기 → TX 중재기
    wire [7:0] arp_tx_data;
    wire       arp_tx_valid;
    wire       arp_tx_sof;
    wire       arp_tx_eof;
    wire       arp_tx_ready;

    // ICMP 응답기 → TX 중재기
    wire [7:0] icmp_tx_data;
    wire       icmp_tx_valid;
    wire       icmp_tx_sof;
    wire       icmp_tx_eof;
    wire       icmp_tx_ready;

    // TX 중재기 → MAC TX
    wire [7:0] arb_tx_data;
    wire       arb_tx_valid;
    wire       arb_tx_sof;
    wire       arb_tx_eof;
    wire       arb_tx_ready;

    // MDIO 초기화
    wire       mdio_mdc;
    wire       mdio_init_done;

    //========================================================================
    // 1. 클럭 생성 (MMCM)
    //    sys_clk (200MHz 차동) → clk_125m + clk_125m_90
    //========================================================================
    clk_gen u_clk_gen (
        .sys_clk_p  (sys_clk_p),
        .sys_clk_n  (sys_clk_n),
        .rst_n      (sys_rst_n),
        .clk_125m   (clk_125m),
        .clk_125m_90(clk_125m_90),
        .clk_200m   (clk_200m),
        .locked     (mmcm_locked)
    );

    //========================================================================
    // 2. 리셋 동기화 (TX 클럭 도메인)
    //    비동기 리셋 → clk_125m 동기 리셋
    //========================================================================
    reset_sync u_reset_sync_tx (
        .clk         (clk_125m),
        .async_rst_n (sys_rst_n),
        .mmcm_locked (mmcm_locked),
        .sync_rst    (tx_rst)
    );

    //========================================================================
    // 3. 리셋 동기화 (RX 클럭 도메인)
    //    비동기 리셋 → gmii_rx_clk 동기 리셋
    //========================================================================
    reset_sync u_reset_sync_rx (
        .clk         (gmii_rx_clk),
        .async_rst_n (sys_rst_n),
        .mmcm_locked (mmcm_locked),
        .sync_rst    (rx_rst)
    );

    //========================================================================
    // 4. RGMII 인터페이스 변환
    //    PHY RGMII 신호 ↔ 내부 GMII 신호
    //========================================================================
    rgmii_if u_rgmii_if (
        .clk_125m    (clk_125m),
        .clk_125m_90 (clk_125m_90),
        .clk_200m    (clk_200m),
        .idelay_rst  (tx_rst),
        // PHY RX (RGMII)
        .phy_rx_clk  (phy_rx_clk),
        .phy_rxd     (phy_rxd),
        .phy_rx_ctl  (phy_rx_ctl),
        // PHY TX (RGMII)
        .phy_tx_clk  (phy_tx_clk),
        .phy_txd     (phy_txd),
        .phy_tx_ctl  (phy_tx_ctl),
        // GMII RX (내부)
        .gmii_rx_clk (gmii_rx_clk),
        .gmii_rxd    (gmii_rxd),
        .gmii_rx_dv  (gmii_rx_dv),
        .gmii_rx_er  (gmii_rx_er),
        // GMII TX (내부)
        .gmii_txd    (gmii_txd),
        .gmii_tx_en  (gmii_tx_en),
        .gmii_tx_er  (gmii_tx_er),
        // IDELAY 상태
        .idelay_rdy  (idelay_rdy)
    );

    //========================================================================
    // 5. Ethernet MAC 수신기
    //    GMII RX → 프레임 데이터 (Preamble/SFD 제거, CRC 검증)
    //========================================================================
    eth_mac_rx u_eth_mac_rx (
        .gmii_rx_clk (gmii_rx_clk),
        .rst         (rx_rst),
        .gmii_rxd    (gmii_rxd),
        .gmii_rx_dv  (gmii_rx_dv),
        .gmii_rx_er  (gmii_rx_er),
        .rx_data     (mac_rx_data),
        .rx_valid    (mac_rx_valid),
        .rx_sof      (mac_rx_sof),
        .rx_eof      (mac_rx_eof),
        .rx_err      (mac_rx_err)
    );

    //========================================================================
    // 6. 패킷 파서 + CDC (원래 클럭 구성 복원)
    //========================================================================
    pkt_parser u_pkt_parser (
        .rx_clk      (gmii_rx_clk),
        .tx_clk      (clk_125m),
        .rst         (tx_rst),
        .rx_rst      (rx_rst),
        .rx_data     (mac_rx_data),
        .rx_valid    (mac_rx_valid),
        .rx_sof      (mac_rx_sof),
        .rx_eof      (mac_rx_eof),
        .rx_err      (mac_rx_err),
        // ARP 출력 (tx_clk 도메인)
        .arp_valid   (arp_rx_valid),
        .arp_data    (arp_rx_data),
        .arp_sof     (arp_rx_sof),
        .arp_eof     (arp_rx_eof),
        // ICMP 출력 (tx_clk 도메인)
        .icmp_valid  (icmp_rx_valid),
        .icmp_data   (icmp_rx_data),
        .icmp_sof    (icmp_rx_sof),
        .icmp_eof    (icmp_rx_eof),
        // 설정
        .local_mac   (LOCAL_MAC),
        .local_ip    (LOCAL_IP)
    );

    //========================================================================
    // 7. ARP 응답기 (정상 경로: pkt_parser → arp_responder)
    //========================================================================
    arp_responder u_arp_responder (
        .clk          (clk_125m),
        .rst          (tx_rst),
        // ARP 수신 (pkt_parser 출력 연결)
        .arp_rx_data  (arp_rx_data),
        .arp_rx_valid (arp_rx_valid),
        .arp_rx_sof   (arp_rx_sof),
        .arp_rx_eof   (arp_rx_eof),
        // ARP 송신 (TX 아비터로 전달)
        .arp_tx_data  (arp_tx_data),
        .arp_tx_valid (arp_tx_valid),
        .arp_tx_sof   (arp_tx_sof),
        .arp_tx_eof   (arp_tx_eof),
        .arp_tx_ready (arp_tx_ready),
        // 설정
        .local_mac    (LOCAL_MAC),
        .local_ip     (LOCAL_IP)
    );

    //========================================================================
    // 8. ICMP 응답기
    //    ICMP Echo Request → Echo Reply 생성
    //========================================================================
    icmp_responder u_icmp_responder (
        .clk           (clk_125m),
        .rst           (tx_rst),
        // ICMP 수신 (파서에서 전달)
        .icmp_rx_data  (icmp_rx_data),
        .icmp_rx_valid (icmp_rx_valid),
        .icmp_rx_sof   (icmp_rx_sof),
        .icmp_rx_eof   (icmp_rx_eof),
        // ICMP 송신 (TX 아비터로 전달)
        .icmp_tx_data  (icmp_tx_data),
        .icmp_tx_valid (icmp_tx_valid),
        .icmp_tx_sof   (icmp_tx_sof),
        .icmp_tx_eof   (icmp_tx_eof),
        .icmp_tx_ready (icmp_tx_ready),
        // 설정
        .local_mac     (LOCAL_MAC),
        .local_ip      (LOCAL_IP)
    );

    //========================================================================
    // 9. TX MUX: ARP/ICMP → eth_mac_tx (우선순위 MUX, arbiter 대체)
    //    동시 전송 불가 (pkt_parser가 1프레임씩 전달하므로 충돌 없음)
    //    ICMP 우선. 둘 다 idle이면 valid=0.
    //========================================================================
    wire [7:0] mux_tx_data;
    wire       mux_tx_valid;
    wire       mux_tx_sof;
    wire       mux_tx_eof;
    wire       mux_tx_ready;

    assign mux_tx_valid = arp_tx_valid | icmp_tx_valid;
    assign mux_tx_data  = icmp_tx_valid ? icmp_tx_data : arp_tx_data;
    assign mux_tx_sof   = icmp_tx_valid ? icmp_tx_sof  : arp_tx_sof;
    assign mux_tx_eof   = icmp_tx_valid ? icmp_tx_eof  : arp_tx_eof;

    assign arp_tx_ready  = mux_tx_ready & ~icmp_tx_valid;
    assign icmp_tx_ready = mux_tx_ready;

    //========================================================================
    // 10. Ethernet MAC 송신기 (CRC 사전 계산 방식)
    //     TX MUX → eth_mac_tx
    //========================================================================
    eth_mac_tx u_eth_mac_tx (
        .clk_125m  (clk_125m),
        .rst       (tx_rst),
        .tx_data   (mux_tx_data),
        .tx_valid  (mux_tx_valid),
        .tx_sof    (mux_tx_sof),
        .tx_eof    (mux_tx_eof),
        .tx_ready  (mux_tx_ready),
        .gmii_txd  (gmii_txd),
        .gmii_tx_en(gmii_tx_en),
        .gmii_tx_er(gmii_tx_er)
    );

    //========================================================================
    // 11. MDIO PHY 초기화
    //========================================================================
    mdio_init u_mdio_init (
        .clk       (clk_125m),
        .rst       (tx_rst),
        .mdc       (mdio_mdc),
        .mdio      (phy_mdio),
        .init_done (mdio_init_done)
    );

    assign phy_mdc = mdio_mdc;

    //========================================================================
    // PHY 리셋 로직
    // 파워온 후 100ms 대기 후 phy_rst_n 해제 (Active Low)
    // 125MHz * 12,500,000 = 100ms
    //========================================================================
    localparam PHY_RST_CNT_MAX = 24'd12_500_000;

    reg [23:0] phy_rst_cnt;
    reg        phy_rst_done;

    always @(posedge clk_125m) begin
        if (tx_rst) begin
            phy_rst_cnt  <= 24'd0;
            phy_rst_done <= 1'b0;
        end else begin
            if (!phy_rst_done) begin
                if (phy_rst_cnt == PHY_RST_CNT_MAX - 24'd1)
                    phy_rst_done <= 1'b1;
                else
                    phy_rst_cnt <= phy_rst_cnt + 24'd1;
            end
        end
    end

    assign phy_rst_n = phy_rst_done;

    //========================================================================
    // LED 로직
    //========================================================================

    //------------------------------------------------------------------------
    // LED[0]: 1Hz Heartbeat
    // 125MHz / 62,500,000 = 2Hz 토글 = 1Hz 점멸
    //------------------------------------------------------------------------
    localparam HEARTBEAT_MAX = 26'd62_500_000;

    reg [25:0] heartbeat_cnt;
    reg        heartbeat_led;

    always @(posedge clk_125m) begin
        if (tx_rst) begin
            heartbeat_cnt <= 26'd0;
            heartbeat_led <= 1'b0;
        end else begin
            if (heartbeat_cnt == HEARTBEAT_MAX - 26'd1) begin
                heartbeat_cnt <= 26'd0;
                heartbeat_led <= ~heartbeat_led;
            end else begin
                heartbeat_cnt <= heartbeat_cnt + 26'd1;
            end
        end
    end

    //------------------------------------------------------------------------
    // LED[1]: Link Up (간이 판단)
    // 최근 1초 내에 gmii_rx_dv가 1번이라도 활성이면 링크 업으로 판단
    //------------------------------------------------------------------------
    localparam LINK_CHECK_MAX = 27'd125_000_000;

    reg [26:0] link_check_cnt;
    reg        link_rx_seen;        // 현재 주기 내 rx_dv 감지 여부
    reg        link_up;             // 이전 주기 결과

    // gmii_rx_dv는 gmii_rx_clk 도메인 → clk_125m 도메인으로 동기화
    (* ASYNC_REG = "TRUE" *) reg [1:0] rx_dv_sync;

    always @(posedge clk_125m) begin
        if (tx_rst)
            rx_dv_sync <= 2'b00;
        else
            rx_dv_sync <= {rx_dv_sync[0], gmii_rx_dv};
    end

    wire rx_dv_synced = rx_dv_sync[1];

    always @(posedge clk_125m) begin
        if (tx_rst) begin
            link_check_cnt <= 27'd0;
            link_rx_seen   <= 1'b0;
            link_up        <= 1'b0;
        end else begin
            if (rx_dv_synced)
                link_rx_seen <= 1'b1;

            if (link_check_cnt == LINK_CHECK_MAX - 27'd1) begin
                link_check_cnt <= 27'd0;
                link_up        <= link_rx_seen;
                link_rx_seen   <= 1'b0;
            end else begin
                link_check_cnt <= link_check_cnt + 27'd1;
            end
        end
    end

    //------------------------------------------------------------------------
    // LED[2]: MAC RX SOF 진단 (Phase 1 — MAC RX 격리 검증)
    // mac_rx_sof가 발생하면 (프레임 수신 시작) ~200ms 점등
    // 점멸 = MAC RX가 프레임을 수신 중, 소등 = MAC RX 미동작
    //------------------------------------------------------------------------
    localparam LED_ONESHOT_MAX = 24'd12_500_000;
    localparam LED_DIAG_MAX = 25'd25_000_000;

    // mac_rx_sof는 gmii_rx_clk 도메인 → clk_125m 2단 동기화
    (* ASYNC_REG = "TRUE" *) reg [1:0] mac_rx_sof_sync;

    always @(posedge clk_125m) begin
        if (tx_rst)
            mac_rx_sof_sync <= 2'b00;
        else
            mac_rx_sof_sync <= {mac_rx_sof_sync[0], mac_rx_sof};
    end

    // 동기화된 신호의 상승 에지 검출
    reg        mac_rx_sof_d;
    wire       rx_sof_pulse = mac_rx_sof_sync[1] & ~mac_rx_sof_d;

    reg [24:0] rx_sof_led_cnt;
    reg        rx_sof_led_active;

    always @(posedge clk_125m) begin
        if (tx_rst) begin
            mac_rx_sof_d      <= 1'b0;
            rx_sof_led_cnt    <= 25'd0;
            rx_sof_led_active <= 1'b0;
        end else begin
            mac_rx_sof_d <= mac_rx_sof_sync[1];

            if (rx_sof_pulse) begin
                rx_sof_led_cnt    <= LED_DIAG_MAX - 25'd1;
                rx_sof_led_active <= 1'b1;
            end else if (rx_sof_led_active) begin
                if (rx_sof_led_cnt == 25'd0)
                    rx_sof_led_active <= 1'b0;
                else
                    rx_sof_led_cnt <= rx_sof_led_cnt - 25'd1;
            end
        end
    end

    //------------------------------------------------------------------------
    // LED[2]: RX Activity (MAC RX SOF 감지)
    //------------------------------------------------------------------------
    //------------------------------------------------------------------------
    // LED[3]: TX Activity (GMII TX 출력 감지)
    //------------------------------------------------------------------------
    reg        gmii_tx_en_d;
    wire       tx_sof_pulse = gmii_tx_en & ~gmii_tx_en_d;

    reg [23:0] tx_led_cnt;
    reg        tx_led_active;

    always @(posedge clk_125m) begin
        if (tx_rst) begin
            gmii_tx_en_d  <= 1'b0;
            tx_led_cnt    <= 24'd0;
            tx_led_active <= 1'b0;
        end else begin
            gmii_tx_en_d <= gmii_tx_en;

            if (tx_sof_pulse) begin
                tx_led_cnt    <= LED_ONESHOT_MAX - 24'd1;
                tx_led_active <= 1'b1;
            end else if (tx_led_active) begin
                if (tx_led_cnt == 24'd0)
                    tx_led_active <= 1'b0;
                else
                    tx_led_cnt <= tx_led_cnt - 24'd1;
            end
        end
    end

    //------------------------------------------------------------------------
    // LED 출력 매핑
    //------------------------------------------------------------------------
    assign led[0] = heartbeat_led;        // 1Hz 점멸
    assign led[1] = link_up;              // 링크 업 상태
    assign led[2] = rx_sof_led_active;    // RX Activity
    assign led[3] = tx_led_active;        // TX Activity

endmodule
