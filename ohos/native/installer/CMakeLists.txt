# libflutify_installer.so: signs a downloaded package with the person's own
# files and hands it to the device's own debugging service. Built by
# tool/ohos/build_installer.sh, which fetches the sources in sources.txt.
cmake_minimum_required(VERSION 3.16)
project(flutify_installer C CXX)

set(SOURCES_DIR "" CACHE PATH "Folder with the checked out sources")
set(OPENSSL_BUILD "" CACHE PATH "Folder OpenSSL was built in")

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_C_VISIBILITY_PRESET hidden)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

set(SIGNER ${SOURCES_DIR}/hapsigner/hapsigntool_cpp)
file(GLOB SIGNER_SOURCES
  ${SIGNER}/cmd/src/params.cpp ${SIGNER}/cmd/src/params_trust_list.cpp
  ${SIGNER}/cmd/src/cmd_util.cpp
  ${SIGNER}/codesigning/*/src/*.cpp ${SIGNER}/common/src/*.cpp
  ${SIGNER}/hap/*/src/*.cpp ${SIGNER}/profile/src/*.cpp
  ${SIGNER}/signer/src/*.cpp ${SIGNER}/utils/src/*.cpp
  ${SIGNER}/zip/src/*.cpp ${SIGNER}/api/src/*.cpp)
file(GLOB SECUREC_SOURCES ${SOURCES_DIR}/securec/src/*.c)
file(GLOB ZLIB_SOURCES ${SOURCES_DIR}/zlib/*.c)

add_library(third_party STATIC
  ${SIGNER_SOURCES} ${SECUREC_SOURCES} ${ZLIB_SOURCES}
  ${SOURCES_DIR}/zlib/contrib/minizip/ioapi.c
  ${SOURCES_DIR}/zlib/contrib/minizip/unzip.c
  ${SOURCES_DIR}/cjson/cJSON.c)
file(GLOB SIGNER_INCLUDES
  ${SIGNER}/*/include ${SIGNER}/codesigning/*/include ${SIGNER}/hap/*/include)
target_include_directories(third_party PUBLIC
  ${SIGNER_INCLUDES} ${SOURCES_DIR}/securec/include ${SOURCES_DIR}/zlib
  ${SOURCES_DIR}/cjson ${OPENSSL_BUILD}/include ${SOURCES_DIR}/openssl/include
  ${SOURCES_DIR}/openssl/crypto/pkcs12 ${SOURCES_DIR}/openssl)
# Some of the signer's files count on headers others bring in.
target_compile_options(third_party PRIVATE -w -ffunction-sections -fdata-sections
  "$<$<COMPILE_LANGUAGE:CXX>:SHELL:-include cstdint -include vector>")
target_link_libraries(third_party PUBLIC ${OPENSSL_BUILD}/libcrypto.a)

add_library(installer STATIC
  src/hap_signer.cpp src/hdc_client.cpp src/signing_material.cpp)
target_include_directories(installer PUBLIC src)
target_compile_options(installer PRIVATE -Wall -Wextra -Wno-unused-parameter
  -Wno-deprecated-declarations)
target_link_libraries(installer PUBLIC third_party)

if(CMAKE_SYSTEM_NAME STREQUAL "OHOS")
  add_library(flutify_installer SHARED src/napi_init.cpp)
  target_compile_options(flutify_installer PRIVATE -Wall -Wextra)
  target_link_libraries(flutify_installer PRIVATE installer ace_napi.z)
  target_link_options(flutify_installer PRIVATE -Wl,--gc-sections
    -Wl,--exclude-libs,ALL -Wl,-z,max-page-size=16384 -Wl,--no-undefined)
else()
  find_package(Threads REQUIRED)
  add_executable(installer_cli test/installer_cli.cpp)
  target_link_libraries(installer_cli PRIVATE installer Threads::Threads
    ${CMAKE_DL_LIBS})
endif()
