set root [file dirname [file normalize [info script]]]
cd $root
open_project FIR_TangNano20K.gprj
set_option -top_module board_top
set_option -use_mode_as_gpio 1
run all
