cmake_minimum_required(VERSION 3.15)
project(ember_hw LANGUAGES CXX)

# Static CRT: the DLL needs no separately installed VC runtime.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

add_library(ember_hw SHARED ember_hw.cpp)
set_property(TARGET ember_hw PROPERTY CXX_STANDARD 17)
set_property(TARGET ember_hw PROPERTY CXX_STANDARD_REQUIRED ON)
set_property(TARGET ember_hw PROPERTY PREFIX "")
target_link_libraries(ember_hw PRIVATE
  ole32 oleaut32 wbemuuid setupapi pdh advapi32 shell32 wtsapi32 winusb)
if(MSVC)
  target_compile_options(ember_hw PRIVATE /W4 /utf-8 /EHsc /permissive-)
endif()
