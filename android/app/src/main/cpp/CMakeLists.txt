cmake_minimum_required(VERSION 3.16)
project(scanflow_pdf LANGUAGES C CXX)

set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "")
set(BUILD_STATIC_LIBS ON CACHE BOOL "")
set(USE_IMPLICIT_CRYPTO OFF CACHE BOOL "")
set(REQUIRE_CRYPTO_NATIVE ON CACHE BOOL "")
add_subdirectory("${SCANFLOW_QPDF_ROOT}" qpdf EXCLUDE_FROM_ALL)
# Upstream's static-only configuration defaults its object target to non-PIC.
set_property(TARGET libqpdf_object PROPERTY POSITION_INDEPENDENT_CODE ON)

add_library(scanflow_pdf SHARED pdf_crypto.cpp)
target_compile_features(scanflow_pdf PRIVATE cxx_std_20)
target_link_libraries(scanflow_pdf PRIVATE libqpdf)
target_link_options(scanflow_pdf PRIVATE "-Wl,--exclude-libs,ALL")
