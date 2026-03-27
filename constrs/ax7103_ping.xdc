##============================================================================
## ax7103_ping.xdc
## AX7103 FPGA 핀 배치 및 타이밍 제약 파일
## 대상 보드: ALINX AX7103 (Artix-7 XC7A100T-2FGG484I)
## 출처: ALINX 공식 예제 (github.com/alinxalinx/AX7103)
##============================================================================

##----------------------------------------------------------------------------
## 기본 설정
##----------------------------------------------------------------------------
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

##----------------------------------------------------------------------------
## 200MHz 차동 시스템 클럭
##----------------------------------------------------------------------------
set_property PACKAGE_PIN R4 [get_ports sys_clk_p]
set_property PACKAGE_PIN T4 [get_ports sys_clk_n]
set_property IOSTANDARD DIFF_SSTL15 [get_ports sys_clk_p]
set_property IOSTANDARD DIFF_SSTL15 [get_ports sys_clk_n]

##----------------------------------------------------------------------------
## 시스템 리셋 (Active Low 버튼) - Bank 35, LVCMOS15
##----------------------------------------------------------------------------
set_property PACKAGE_PIN T6 [get_ports sys_rst_n]
set_property IOSTANDARD LVCMOS15 [get_ports sys_rst_n]

##----------------------------------------------------------------------------
## PHY1 RGMII 인터페이스 (KSZ9031RNX) - LVCMOS33
##----------------------------------------------------------------------------

## PHY RX 클럭
set_property PACKAGE_PIN B17 [get_ports phy_rx_clk]
set_property IOSTANDARD LVCMOS33 [get_ports phy_rx_clk]

## PHY RX 데이터 [3:0]
set_property PACKAGE_PIN A16 [get_ports {phy_rxd[0]}]
set_property PACKAGE_PIN B18 [get_ports {phy_rxd[1]}]
set_property PACKAGE_PIN C18 [get_ports {phy_rxd[2]}]
set_property PACKAGE_PIN C19 [get_ports {phy_rxd[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {phy_rxd[*]}]

## PHY RX 컨트롤 (DV)
set_property PACKAGE_PIN A15 [get_ports phy_rx_ctl]
set_property IOSTANDARD LVCMOS33 [get_ports phy_rx_ctl]

## PHY TX 클럭
set_property PACKAGE_PIN E18 [get_ports phy_tx_clk]
set_property IOSTANDARD LVCMOS33 [get_ports phy_tx_clk]
set_property SLEW FAST [get_ports phy_tx_clk]

## PHY TX 데이터 [3:0]
set_property PACKAGE_PIN C20 [get_ports {phy_txd[0]}]
set_property PACKAGE_PIN D20 [get_ports {phy_txd[1]}]
set_property PACKAGE_PIN A19 [get_ports {phy_txd[2]}]
set_property PACKAGE_PIN A18 [get_ports {phy_txd[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {phy_txd[*]}]
set_property SLEW FAST [get_ports {phy_txd[*]}]

## PHY TX 컨트롤 (EN)
set_property PACKAGE_PIN F18 [get_ports phy_tx_ctl]
set_property IOSTANDARD LVCMOS33 [get_ports phy_tx_ctl]
set_property SLEW FAST [get_ports phy_tx_ctl]

##----------------------------------------------------------------------------
## PHY MDIO 인터페이스
##----------------------------------------------------------------------------
set_property PACKAGE_PIN B16 [get_ports phy_mdc]
set_property PACKAGE_PIN B15 [get_ports phy_mdio]
set_property IOSTANDARD LVCMOS33 [get_ports phy_mdc]
set_property IOSTANDARD LVCMOS33 [get_ports phy_mdio]

##----------------------------------------------------------------------------
## PHY 리셋
##----------------------------------------------------------------------------
set_property PACKAGE_PIN D16 [get_ports phy_rst_n]
set_property IOSTANDARD LVCMOS33 [get_ports phy_rst_n]

##----------------------------------------------------------------------------
## LED [3:0]
##----------------------------------------------------------------------------
set_property PACKAGE_PIN B13 [get_ports {led[0]}]
set_property PACKAGE_PIN C13 [get_ports {led[1]}]
set_property PACKAGE_PIN D14 [get_ports {led[2]}]
set_property PACKAGE_PIN D15 [get_ports {led[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[*]}]

##============================================================================
## 타이밍 제약
##============================================================================

##----------------------------------------------------------------------------
## 주 클럭 정의
##----------------------------------------------------------------------------
## 200MHz 시스템 클럭
create_clock -period 5.000 -name sys_clk [get_ports sys_clk_p]

## 125MHz PHY RX 클럭 (PHY에서 제공)
create_clock -period 8.000 -name phy_rx_clk [get_ports phy_rx_clk]

## RGMII RX: IDELAY에 대한 false path (FIXED 모드이므로 타이밍 분석 불필요)
set_false_path -from [get_ports {phy_rxd[*] phy_rx_ctl}]

##----------------------------------------------------------------------------
## RGMII RX 입력 지연 제약
## KSZ9031 내부 지연 활성화 시 데이터가 클럭 중앙 정렬
##----------------------------------------------------------------------------
set_input_delay -clock phy_rx_clk -min -0.5 [get_ports {phy_rxd[*] phy_rx_ctl}]
set_input_delay -clock phy_rx_clk -max  0.5 [get_ports {phy_rxd[*] phy_rx_ctl}]
set_input_delay -clock phy_rx_clk -clock_fall -min -0.5 [get_ports {phy_rxd[*] phy_rx_ctl}] -add_delay
set_input_delay -clock phy_rx_clk -clock_fall -max  0.5 [get_ports {phy_rxd[*] phy_rx_ctl}] -add_delay

##----------------------------------------------------------------------------
## RGMII TX 출력 지연 제약
##----------------------------------------------------------------------------
create_clock -period 8.000 -name virt_tx_clk

set_output_delay -clock virt_tx_clk -min -0.5 [get_ports {phy_txd[*] phy_tx_ctl}]
set_output_delay -clock virt_tx_clk -max  0.5 [get_ports {phy_txd[*] phy_tx_ctl}]
set_output_delay -clock virt_tx_clk -clock_fall -min -0.5 [get_ports {phy_txd[*] phy_tx_ctl}] -add_delay
set_output_delay -clock virt_tx_clk -clock_fall -max  0.5 [get_ports {phy_txd[*] phy_tx_ctl}] -add_delay

##----------------------------------------------------------------------------
## False Path 제약
##----------------------------------------------------------------------------
## 리셋 입력은 타이밍 분석 제외
set_false_path -from [get_ports sys_rst_n]

## RX/TX 클럭 도메인 간 경로 (CDC 별도 처리)
set_false_path -from [get_clocks phy_rx_clk] -to [get_clocks -of_objects [get_pins u_clk_gen/u_mmcm/CLKOUT0]]
set_false_path -from [get_clocks -of_objects [get_pins u_clk_gen/u_mmcm/CLKOUT0]] -to [get_clocks phy_rx_clk]

##----------------------------------------------------------------------------
## 기타 속성
##----------------------------------------------------------------------------
## 비트스트림 압축
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]

## 미사용 핀 풀업
set_property BITSTREAM.CONFIG.UNUSEDPIN PULLUP [current_design]

## SPI 설정 (QSPI Flash)
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property CONFIG_MODE SPIx4 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 50 [current_design]
