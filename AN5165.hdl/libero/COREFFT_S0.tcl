# Creates and configures COREFFT_S0, a streaming 256-point CoreFFT for the DSP port's second FFT (PFSOC_DSP_SHARED_TOP with StreamFft = 1).
# The AN5165 design's COREFFT_C0 is the in-place architecture, which takes one frame at a time; this one takes a frame of 256 complex
# samples as one sample a clock and puts out the bins in natural order, and the next frame may follow at once. It has 16-bit data, and a
# scale schedule that divides the result by 512 (the conservative schedule of the CoreFFT user guide, Table 1-3, for 256 points), which
# no input can overflow. It comes from another version of CoreFFT than the in-place core, because Libero 2026.1 keeps the package files of
# one version of a core only, and fails when one project holds two architectures of one version. The generator takes the schedule from the STAGE_n checkboxes (STAGE_1 is bit 0 of the schedule, which is 10 10 10 11
# here) and ignores SCALE_SCH. The script expects $COREFFT_STRMver (8.1.100).
create_and_configure_core -core_vlnv Actel:DirectCore:COREFFT:$COREFFT_STRMver -component_name {COREFFT_S0} -params {\
"AXI4S_IN_DATA:32"  \
"AXI4S_OUT_DATA:32"  \
"CFG_ARCH:2"  \
"DATA_BITS:16"  \
"FFT_SIZE:256"  \
"FPGA_FAMILY:27"  \
"INVERSE:0"  \
"MEMBUF:1"  \
"NATIV_AXI4:false"  \
"ORDER:1"  \
"POINTS:256"  \
"SCALE:0"  \
"SCALE_EXP_ON:false"  \
"SCALE_ON:true"  \
"SCALE_SCH:171"  \
"STAGE_1:true"  \
"STAGE_2:true"  \
"STAGE_3:false"  \
"STAGE_4:true"  \
"STAGE_5:false"  \
"STAGE_6:true"  \
"STAGE_7:false"  \
"STAGE_8:true"  \
"STAGE_9:false"  \
"STAGE_10:false"  \
"STAGE_11:false"  \
"STAGE_12:false"  \
"TWID_BITS:18"  \
"URAM_MAXDEPTH:256"  \
"WIDTH:16"   }
