cmake_minimum_required(VERSION 3.16)
project(pbr_texgen CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(PNG REQUIRED)
find_package(Threads REQUIRED)

add_executable(pbr_texgen pbr_texgen.cpp)
target_compile_options(pbr_texgen PRIVATE -O3 -Wall -Wextra)
target_link_libraries(pbr_texgen PRIVATE PNG::PNG Threads::Threads)
