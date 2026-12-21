cmake_minimum_required(VERSION 3.18)
project(mdview_jni C)

# core는 복사하지 않고 상대 경로로 참조한다 (android/app/src/main/cpp → MD뷰어앱/core)
get_filename_component(MDV_CORE "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../core" ABSOLUTE)

# 디버그 빌드에서도 파서 속도를 실제와 비슷하게 측정할 수 있도록 -O2 고정
set(CMAKE_C_FLAGS_DEBUG "-O2 -g")
set(CMAKE_C_FLAGS_RELEASE "-O2 -DNDEBUG")
set(CMAKE_C_FLAGS_RELWITHDEBINFO "-O2 -g -DNDEBUG")

set(CMARK_TESTS OFF CACHE BOOL "" FORCE)
set(CMARK_SHARED OFF CACHE BOOL "" FORCE)
set(CMARK_STATIC ON CACHE BOOL "" FORCE)
# EXCLUDE_FROM_ALL: cmark-gfm 실행 파일·man 등은 빌드하지 않고 우리가 링크하는 정적 라이브러리만 빌드
add_subdirectory("${MDV_CORE}/cmark-gfm" "${CMAKE_BINARY_DIR}/cmark-gfm" EXCLUDE_FROM_ALL)

add_library(mdview_jni SHARED
    mdview_jni.c
    "${MDV_CORE}/mdview/mdview.c")

target_include_directories(mdview_jni PRIVATE
    "${MDV_CORE}/mdview"
    "${MDV_CORE}/cmark-gfm/src"
    "${MDV_CORE}/cmark-gfm/extensions"
    "${CMAKE_BINARY_DIR}/cmark-gfm/src"
    "${CMAKE_BINARY_DIR}/cmark-gfm/extensions")
target_compile_definitions(mdview_jni PRIVATE CMARK_GFM_STATIC_DEFINE CMARK_GFM_EXTENSIONS_STATIC_DEFINE)
target_link_libraries(mdview_jni libcmark-gfm-extensions_static libcmark-gfm_static)
target_link_options(mdview_jni PRIVATE "-Wl,--gc-sections" "-Wl,-z,max-page-size=16384")
