set root [file dirname [file normalize [info script]]]
cd $root
open_project FIR_BIST_TangNano20K.gprj
set_option -top_module fir_bist_top
set_option -use_mode_as_gpio 1
run all
