//============================================================================
// rgmii_if.v
// RGMII 인터페이스 모듈
// RX: IDELAY + IDDR로 4비트 DDR → 8비트 SDR 변환 (Hold 타이밍 보정)
// TX: ODDR로 8비트 SDR → 4비트 DDR 변환
//============================================================================

`timescale 1ns / 1ps

module rgmii_if (
    // 시스템 클럭
    input  wire       clk_125m,         // 125MHz TX 클럭
    input  wire       clk_125m_90,      // 125MHz 90도 위상 (TX 클럭 출력용)
    input  wire       clk_200m,         // 200MHz IDELAYCTRL 기준 클럭
    input  wire       idelay_rst,       // IDELAYCTRL 리셋

    // RGMII PHY 측 신호 (외부 핀)
    input  wire       phy_rx_clk,
    input  wire [3:0] phy_rxd,
    input  wire       phy_rx_ctl,
    output wire [3:0] phy_txd,
    output wire       phy_tx_ctl,
    output wire       phy_tx_clk,

    // GMII 내부 신호 (MAC 측)
    output wire [7:0] gmii_rxd,
    output wire       gmii_rx_dv,
    output wire       gmii_rx_er,
    output wire       gmii_rx_clk,
    input  wire [7:0] gmii_txd,
    input  wire       gmii_tx_en,
    input  wire       gmii_tx_er,

    // IDELAYCTRL 상태
    output wire       idelay_rdy
);

    //========================================================================
    // IDELAYCTRL: 200MHz 기준 클럭 기반 IDELAY 보정
    // RGMII RX Hold 타이밍 보정에 필수
    //========================================================================
    (* IODELAY_GROUP = "rgmii_delay" *)
    IDELAYCTRL u_idelayctrl (
        .RDY    (idelay_rdy),
        .REFCLK (clk_200m),
        .RST    (idelay_rst)
    );

    //========================================================================
    // RX 경로: IDELAY → IDDR (RGMII DDR → GMII SDR)
    //========================================================================

    // RX 클럭 분배:
    // BUFIO: 낮은 지연으로 IDDR 구동 (IO bank 내부만)
    // BUFR:  패브릭 로직(MAC RX 등) 구동
    wire phy_rx_clk_bufio;  // IDDR용 (저지연)
    wire phy_rx_clk_bufr;   // 패브릭용

    BUFIO u_bufio_rx_clk (
        .I (phy_rx_clk),
        .O (phy_rx_clk_bufio)
    );

    BUFR #(
        .BUFR_DIVIDE ("BYPASS"),
        .SIM_DEVICE  ("7SERIES")
    ) u_bufr_rx_clk (
        .I   (phy_rx_clk),
        .O   (phy_rx_clk_bufr),
        .CE  (1'b1),
        .CLR (1'b0)
    );

    assign gmii_rx_clk = phy_rx_clk_bufr;

    //------------------------------------------------------------------------
    // RX 데이터: IDELAY → IDDR
    // IDELAY_VALUE 조정으로 Hold 타이밍 보정
    // 1 tap ≈ 78ps @ 200MHz ref, 20 taps ≈ 1.56ns
    //------------------------------------------------------------------------
    localparam IDELAY_VALUE = 0;   // BUFIO 사용 시 IDELAY 최소화 (필요시 조정)

    wire [3:0] phy_rxd_delayed;
    wire       phy_rx_ctl_delayed;

    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : gen_rx_delay
            // IDELAY: 입력 데이터 지연
            (* IODELAY_GROUP = "rgmii_delay" *)
            IDELAYE2 #(
                .IDELAY_TYPE           ("FIXED"),
                .IDELAY_VALUE          (IDELAY_VALUE),
                .HIGH_PERFORMANCE_MODE ("TRUE"),
                .SIGNAL_PATTERN        ("DATA"),
                .REFCLK_FREQUENCY      (200.0),
                .CINVCTRL_SEL          ("FALSE"),
                .PIPE_SEL              ("FALSE"),
                .DELAY_SRC             ("IDATAIN")
            ) u_idelay_rxd (
                .DATAOUT      (phy_rxd_delayed[i]),
                .DATAIN       (1'b0),
                .IDATAIN      (phy_rxd[i]),
                .C            (1'b0),
                .CE           (1'b0),
                .INC          (1'b0),
                .REGRST       (1'b0),
                .CNTVALUEIN   (5'd0),
                .CNTVALUEOUT  (),
                .CINVCTRL     (1'b0),
                .LD           (1'b0),
                .LDPIPEEN     (1'b0)
            );

            // IDDR: DDR → SDR 변환
            IDDR #(
                .DDR_CLK_EDGE ("SAME_EDGE_PIPELINED"),
                .INIT_Q1      (1'b0),
                .INIT_Q2      (1'b0),
                .SRTYPE       ("SYNC")
            ) u_iddr_rxd (
                .Q1 (gmii_rxd[i]),
                .Q2 (gmii_rxd[i + 4]),
                .C  (phy_rx_clk_bufio),
                .CE (1'b1),
                .D  (phy_rxd_delayed[i]),
                .R  (1'b0),
                .S  (1'b0)
            );
        end
    endgenerate

    //------------------------------------------------------------------------
    // RX 컨트롤: IDELAY → IDDR
    //------------------------------------------------------------------------
    (* IODELAY_GROUP = "rgmii_delay" *)
    IDELAYE2 #(
        .IDELAY_TYPE           ("FIXED"),
        .IDELAY_VALUE          (IDELAY_VALUE),
        .HIGH_PERFORMANCE_MODE ("TRUE"),
        .SIGNAL_PATTERN        ("DATA"),
        .REFCLK_FREQUENCY      (200.0),
        .CINVCTRL_SEL          ("FALSE"),
        .PIPE_SEL              ("FALSE"),
        .DELAY_SRC             ("IDATAIN")
    ) u_idelay_rx_ctl (
        .DATAOUT      (phy_rx_ctl_delayed),
        .DATAIN       (1'b0),
        .IDATAIN      (phy_rx_ctl),
        .C            (1'b0),
        .CE           (1'b0),
        .INC          (1'b0),
        .REGRST       (1'b0),
        .CNTVALUEIN   (5'd0),
        .CNTVALUEOUT  (),
        .CINVCTRL     (1'b0),
        .LD           (1'b0),
        .LDPIPEEN     (1'b0)
    );

    wire rx_ctl_rising;
    wire rx_ctl_falling;

    IDDR #(
        .DDR_CLK_EDGE ("SAME_EDGE_PIPELINED"),
        .INIT_Q1      (1'b0),
        .INIT_Q2      (1'b0),
        .SRTYPE       ("SYNC")
    ) u_iddr_rx_ctl (
        .Q1 (rx_ctl_rising),
        .Q2 (rx_ctl_falling),
        .C  (phy_rx_clk_bufio),
        .CE (1'b1),
        .D  (phy_rx_ctl_delayed),
        .R  (1'b0),
        .S  (1'b0)
    );

    assign gmii_rx_dv = rx_ctl_rising;
    assign gmii_rx_er = rx_ctl_rising ^ rx_ctl_falling;

    //========================================================================
    // TX 경로: GMII SDR → RGMII DDR (변경 없음)
    //========================================================================

    generate
        for (i = 0; i < 4; i = i + 1) begin : gen_tx_oddr
            ODDR #(
                .DDR_CLK_EDGE ("SAME_EDGE"),
                .INIT         (1'b0),
                .SRTYPE       ("SYNC")
            ) u_oddr_txd (
                .Q  (phy_txd[i]),
                .C  (clk_125m),
                .CE (1'b1),
                .D1 (gmii_txd[i]),
                .D2 (gmii_txd[i + 4]),
                .R  (1'b0),
                .S  (1'b0)
            );
        end
    endgenerate

    ODDR #(
        .DDR_CLK_EDGE ("SAME_EDGE"),
        .INIT         (1'b0),
        .SRTYPE       ("SYNC")
    ) u_oddr_tx_ctl (
        .Q  (phy_tx_ctl),
        .C  (clk_125m),
        .CE (1'b1),
        .D1 (gmii_tx_en),
        .D2 (gmii_tx_en ^ gmii_tx_er),
        .R  (1'b0),
        .S  (1'b0)
    );

    ODDR #(
        .DDR_CLK_EDGE ("SAME_EDGE"),
        .INIT         (1'b0),
        .SRTYPE       ("SYNC")
    ) u_oddr_tx_clk (
        .Q  (phy_tx_clk),
        .C  (clk_125m_90),
        .CE (1'b1),
        .D1 (1'b1),
        .D2 (1'b0),
        .R  (1'b0),
        .S  (1'b0)
    );

endmodule
