cmake_minimum_required(VERSION 3.16)
project(GMTPC_SFX LANGUAGES CXX RC)
set(CMAKE_CXX_STANDARD 17)
add_executable(GMTPC.recorder WIN32 sfx_main.cpp sfx.rc)
target_link_libraries(GMTPC.recorder PRIVATE shell32)
set_target_properties(GMTPC.recorder PROPERTIES
  MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>"
)
