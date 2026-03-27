#============================================================================
# create_project.tcl
# Vivado 프로젝트 생성 스크립트
#
# 대상 디바이스: Artix-7 XC7A100T-2FGG484I (ALINX AX7103)
# 사용법: vivado -mode batch -source scripts/create_project.tcl
#============================================================================

# 프로젝트 디렉토리 기준 경로 설정
set proj_dir  [file normalize [file dirname [info script]]/..]
set proj_name "ax7103_ping"
set part       "xc7a100tfgg484-2"

puts "============================================"
puts " 프로젝트 생성: $proj_name"
puts " 디바이스: $part"
puts " 경로: $proj_dir"
puts "============================================"

#------------------------------------------------------------------------
# 기존 프로젝트 존재 시 삭제
#------------------------------------------------------------------------
if {[file exists $proj_dir/vivado_proj]} {
    puts "기존 프로젝트 디렉토리 삭제: $proj_dir/vivado_proj"
    file delete -force $proj_dir/vivado_proj
}

#------------------------------------------------------------------------
# 프로젝트 생성
#------------------------------------------------------------------------
create_project $proj_name $proj_dir/vivado_proj -part $part -force
set_property target_language Verilog [current_project]

#------------------------------------------------------------------------
# 리포트 출력 디렉토리 생성
#------------------------------------------------------------------------
file mkdir $proj_dir/vivado_proj/reports

#------------------------------------------------------------------------
# RTL 소스 파일 추가
#------------------------------------------------------------------------
set src_files [glob -nocomplain $proj_dir/src/*.v]
if {[llength $src_files] > 0} {
    add_files $src_files
    puts "RTL 소스 추가: [llength $src_files]개 파일"
    foreach f $src_files {
        puts "  - [file tail $f]"
    }
} else {
    puts "경고: RTL 소스 파일이 없습니다 ($proj_dir/src/)"
}

#------------------------------------------------------------------------
# 제약(Constraints) 파일 추가
#------------------------------------------------------------------------
set xdc_files [glob -nocomplain $proj_dir/constrs/*.xdc]
if {[llength $xdc_files] > 0} {
    add_files -fileset constrs_1 $xdc_files
    puts "제약 파일 추가: [llength $xdc_files]개 파일"
} else {
    puts "경고: XDC 파일이 없습니다 ($proj_dir/constrs/)"
}

#------------------------------------------------------------------------
# 시뮬레이션 파일 추가
#------------------------------------------------------------------------
set sim_files [glob -nocomplain $proj_dir/sim/tb_*.v]
if {[llength $sim_files] > 0} {
    add_files -fileset sim_1 $sim_files
    puts "시뮬레이션 파일 추가: [llength $sim_files]개 파일"
    foreach f $sim_files {
        puts "  - [file tail $f]"
    }
} else {
    puts "경고: 테스트벤치 파일이 없습니다 ($proj_dir/sim/)"
}

#------------------------------------------------------------------------
# Top 모듈 설정
#------------------------------------------------------------------------
set_property top top_ping [current_fileset]
set_property top tb_top_ping [get_filesets sim_1]

#------------------------------------------------------------------------
# 컴파일 순서 갱신
#------------------------------------------------------------------------
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

#------------------------------------------------------------------------
# 시뮬레이션 설정
#------------------------------------------------------------------------
set_property -name {xsim.simulate.runtime} -value {1ms} -objects [get_filesets sim_1]

puts "============================================"
puts " 프로젝트 생성 완료: $proj_dir/vivado_proj/$proj_name.xpr"
puts "============================================"
