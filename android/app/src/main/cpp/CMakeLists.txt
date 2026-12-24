cmake_minimum_required(VERSION 3.22)
project(reader C)

add_library(reader SHARED reader.c)
set_target_properties(reader PROPERTIES C_STANDARD 11 C_VISIBILITY_PRESET hidden)
target_compile_options(reader PRIVATE -Wall -Wextra -Werror -Wno-unused-parameter)
target_link_libraries(reader PRIVATE dl)
