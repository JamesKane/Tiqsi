# SPDX-License-Identifier: BSD-2-Clause
#
# The two libraries and their tests, in one configuration (docs/designs/build-and-harness.md §2).
# tools/dev calls it; TQ_CONFIGURATION is oracle, macho or elf.
cmake_minimum_required(VERSION 3.25)
# C++ is for tests alone: an exception must pass its frames (docs/lld/exceptions.md §6).
project(Tiqsi VERSION 0.1 LANGUAGES C OBJC CXX OBJCXX ASM)

set(TQ_CONFIGURATION "" CACHE STRING "oracle, macho or elf")
if(NOT TQ_CONFIGURATION MATCHES "^(oracle|macho|elf)$")
    message(FATAL_ERROR "TQ_CONFIGURATION is oracle, macho or elf")
endif()

set(CMAKE_C_STANDARD 11)
set(CMAKE_OBJC_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_OBJCXX_STANDARD 17)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
add_compile_options(-Wall -Wextra -Werror -fblocks -fexceptions)
add_compile_options($<$<COMPILE_LANGUAGE:OBJC,OBJCXX>:-fobjc-exceptions>)

# ---- Where the headers and the runtime come from

add_library(tq_system INTERFACE)
if(TQ_CONFIGURATION STREQUAL "macho")
    # Only the SDK's plain headers (libobjc's and libSystem's). Its frameworks are not searched, so a
    # header that ours lack is an error and is never Apple's.
    # As an option, since CMake leaves out an include directory that it thinks the compiler has.
    target_compile_options(tq_system INTERFACE -nostdlibinc
        "$<$<COMPILE_LANGUAGE:CXX,OBJCXX>:SHELL:-isystem ${CMAKE_OSX_SYSROOT}/usr/include/c++/v1>"
        "SHELL:-isystem ${CMAKE_OSX_SYSROOT}/usr/include")
    target_link_libraries(tq_system INTERFACE objc)
elseif(TQ_CONFIGURATION STREQUAL "elf")
    target_compile_definitions(tq_system INTERFACE _GNU_SOURCE) # dladdr, on Linux
    find_path(OBJC_INCLUDE objc/objc-arc.h REQUIRED)
    find_library(OBJC_LIBRARY objc REQUIRED)
    target_compile_options(tq_system INTERFACE $<$<COMPILE_LANGUAGE:OBJC,OBJCXX>:-fobjc-runtime=gnustep-2.2>)
    target_include_directories(tq_system SYSTEM INTERFACE ${OBJC_INCLUDE})
    target_link_libraries(tq_system INTERFACE ${OBJC_LIBRARY})
    target_link_options(tq_system INTERFACE -fuse-ld=lld)
    # After the runtime, whose blocks are objects: libdispatch brings a blocks runtime of its own.
    find_path(DISPATCH_INCLUDE dispatch/dispatch.h REQUIRED)
    find_library(DISPATCH_LIBRARY dispatch REQUIRED)
    target_include_directories(tq_system SYSTEM INTERFACE ${DISPATCH_INCLUDE})
    target_link_libraries(tq_system INTERFACE ${DISPATCH_LIBRARY})
endif()

# ICU, which Sources/Platform alone sees (docs/lld/locale-seam.md §1). TQ_ICU is a folder with include and lib.
if(NOT TQ_CONFIGURATION STREQUAL "oracle")
    set(TQ_ICU "" CACHE PATH "Where ICU is, if the system has none")
    option(TQ_ICU_CORE "Link libicucore, whose functions have no version in their names (macOS programs' own)" OFF)
    find_path(ICU_INCLUDE unicode/ucol.h HINTS ${TQ_ICU}/include REQUIRED)
    if(TQ_ICU_CORE)
        set(ICU_LIBRARIES icucore)
        set(ICU_OPTIONS -DU_DISABLE_RENAMING=1)
    else()
        foreach(library icui18n icuuc)
            find_library(ICU_${library} ${library} HINTS ${TQ_ICU}/lib REQUIRED)
            list(APPEND ICU_LIBRARIES ${ICU_${library}})
        endforeach()
    endif()
endif()

# libffi, which TqCall.c alone sees (docs/lld/forwarding.md §1). On a Mac it is the system's, in the SDK.
if(TQ_CONFIGURATION STREQUAL "macho")
    set(FFI_LIBRARY ffi)
elseif(TQ_CONFIGURATION STREQUAL "elf")
    find_path(FFI_INCLUDE ffi.h REQUIRED)
    find_library(FFI_LIBRARY ffi REQUIRED)
endif()

# libcurl, which TqTransport.c alone sees (docs/lld/transport.md). TQ_CURL is a folder with include and lib. The tests of TLS need the OpenSSL
# that is there too, in each configuration.
set(TQ_CURL "" CACHE PATH "Where libcurl and OpenSSL are, if the system has none")
option(TQ_CURL_SYSTEM "Use the libcurl of macOS, by its path (macOS programs' own)" OFF)
find_path(CURL_INCLUDE curl/curl.h HINTS ${TQ_CURL}/include REQUIRED)
if(TQ_CURL_SYSTEM)
    set(CURL_LIBRARY /usr/lib/libcurl.4.dylib)
elseif(NOT TQ_CONFIGURATION STREQUAL "oracle")
    find_library(CURL_LIBRARY curl HINTS ${TQ_CURL}/lib REQUIRED)
endif()
find_path(SSL_INCLUDE openssl/ssl.h HINTS ${TQ_CURL}/include REQUIRED)
find_library(SSL_LIBRARY ssl HINTS ${TQ_CURL}/lib REQUIRED)
find_library(CRYPTO_LIBRARY crypto HINTS ${TQ_CURL}/lib REQUIRED)

# ---- The libraries

if(NOT TQ_CONFIGURATION STREQUAL "oracle")
    file(GLOB CF_SOURCES CONFIGURE_DEPENDS Sources/CoreFoundation/*.c Sources/CoreFoundation/*.m Sources/CoreFoundation/*.S
        Sources/unicode/*.c Sources/apache/*.c Sources/Platform/*.c)
    file(GLOB FOUNDATION_SOURCES CONFIGURE_DEPENDS Sources/Foundation/*.c Sources/Foundation/*.m)
    add_library(CoreFoundation SHARED ${CF_SOURCES})
    add_library(Foundation SHARED ${FOUNDATION_SOURCES})
    foreach(library CoreFoundation Foundation)
        target_include_directories(${library} PUBLIC Headers PRIVATE Sources/CoreFoundation)
        target_link_libraries(${library} PUBLIC tq_system)
        target_compile_options(${library} PRIVATE -fvisibility=hidden)
    endforeach()
    target_link_libraries(Foundation PUBLIC CoreFoundation)
    target_link_libraries(CoreFoundation PRIVATE ${ICU_LIBRARIES} ${FFI_LIBRARY})
    set_source_files_properties(Sources/Foundation/TqTransport.c PROPERTIES COMPILE_OPTIONS "-I${CURL_INCLUDE}")
    if(TQ_CONFIGURATION STREQUAL "macho") # opened when it is first used
        set_source_files_properties(Sources/Foundation/TqTransport.c PROPERTIES COMPILE_DEFINITIONS "TQ_CURL_PATH=\"${CURL_LIBRARY}\"")
    else()
        target_link_libraries(Foundation PRIVATE ${CURL_LIBRARY})
    endif()
    if(FFI_INCLUDE)
        set_source_files_properties(Sources/CoreFoundation/TqCall.c PROPERTIES COMPILE_OPTIONS "-I${FFI_INCLUDE}")
    endif()
    set_source_files_properties(Sources/Platform/TqICU.c Sources/Platform/TqICUFormats.c PROPERTIES COMPILE_OPTIONS "-I${ICU_INCLUDE};${ICU_OPTIONS}")

    if(TQ_CONFIGURATION STREQUAL "macho")
        # Found by path in the build. The names that programs have in their load commands are given at the
        # install, since dyld would take those from Apple's own here.
        # The versions are those in the programs' load commands too (docs/requirements/binary-interface.md §2).
        set_target_properties(CoreFoundation Foundation PROPERTIES FRAMEWORK TRUE
            MACHO_CURRENT_VERSION 3423.0.0 INSTALL_NAME_DIR /System/Library/Frameworks)
        set_target_properties(CoreFoundation PROPERTIES FRAMEWORK_VERSION A MACHO_COMPATIBILITY_VERSION 150.0.0
            MACOSX_FRAMEWORK_IDENTIFIER com.apple.CoreFoundation)
        set_target_properties(Foundation PROPERTIES FRAMEWORK_VERSION C MACHO_COMPATIBILITY_VERSION 300.0.0
            MACOSX_FRAMEWORK_IDENTIFIER com.apple.Foundation)

        # Each library is the ones below it too, as Apple's are (docs/designs/build-and-harness.md §3).
        target_link_options(CoreFoundation PRIVATE "LINKER:-reexport-lobjc")
        target_link_options(Foundation PRIVATE "LINKER:-reexport-lobjc"
            "LINKER:-reexport_library,$<TARGET_FILE:CoreFoundation>")
        target_link_options(CoreFoundation PRIVATE
            "LINKER:-alias,_OBJC_CLASS_$_TqCFConstantString,___CFConstantStringClassReference")
    else()
        # A toolchain's own CoreFoundation may be in the same process, so the files are named for us.
        set_target_properties(CoreFoundation PROPERTIES OUTPUT_NAME TiqsiCoreFoundation VERSION 0.1 SOVERSION 0)
        set_target_properties(Foundation PROPERTIES OUTPUT_NAME TiqsiFoundation VERSION 0.1 SOVERSION 0)
        target_link_options(CoreFoundation PRIVATE
            "LINKER:--defsym=__CFConstantStringClassReference=._OBJC_CLASS_TqCFConstantString")
        target_link_options(CoreFoundation PRIVATE LINKER:-z,defs)
        target_link_libraries(CoreFoundation PRIVATE m pthread ${CMAKE_DL_LIBS})
        target_link_options(Foundation PRIVATE LINKER:-z,defs)
        target_link_libraries(Foundation PRIVATE m pthread ${CMAKE_DL_LIBS})
    endif()

    include(cmake/install.cmake)

    # Each public header alone, CoreFoundation's as C too.
    file(GLOB headers CONFIGURE_DEPENDS RELATIVE ${CMAKE_SOURCE_DIR}/Headers Headers/*/*.h)
    foreach(header IN LISTS headers)
        string(MAKE_C_IDENTIFIER ${header} name)
        file(CONFIGURE OUTPUT headers/${name}.m CONTENT "#import <${header}>\n" @ONLY)
        list(APPEND header_checks ${CMAKE_BINARY_DIR}/headers/${name}.m)
        if(header MATCHES "^(CoreFoundation|Kit)/")
            file(CONFIGURE OUTPUT headers/${name}.c CONTENT "#include <${header}>\n" @ONLY)
            list(APPEND header_checks ${CMAKE_BINARY_DIR}/headers/${name}.c)
        endif()
    endforeach()
    add_library(headers OBJECT ${header_checks})
    target_include_directories(headers PRIVATE Headers)
    target_link_libraries(headers PRIVATE tq_system)
endif()

# ---- The tests: one executable for each folder of Tests/

# Code that a test loads. It names no library, so it is the same file for Apple's and for ours.
add_library(plugin MODULE Tests/Fixtures/plugin/plugin.m)
if(APPLE)
    target_link_options(plugin PRIVATE -undefined dynamic_lookup)
endif()
if(NOT TQ_CONFIGURATION STREQUAL "oracle")
    target_link_libraries(plugin PRIVATE tq_system)
endif()

string(TOUPPER ${TQ_CONFIGURATION} configuration_name)
function(tq_test subject output)
    file(GLOB sources CONFIGURE_DEPENDS ${ARGN}/*.c ${ARGN}/*.m ${ARGN}/*.cc ${ARGN}/*.mm)
    add_executable(test-${subject} ${sources} Tests/Harness/tq.c)
    set_target_properties(test-${subject} PROPERTIES
        OUTPUT_NAME ${subject} RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/${output})
    target_compile_definitions(test-${subject} PRIVATE
        TQ_CONFIGURATION=TQ_${configuration_name} TQ_SUBJECT="${subject}" TQ_PLUGIN="$<TARGET_FILE:plugin>")
    add_dependencies(test-${subject} plugin)
    target_link_libraries(test-${subject} PRIVATE m $<$<STREQUAL:${TQ_CONFIGURATION},elf>:pthread>)
endfunction()

file(GLOB subjects CONFIGURE_DEPENDS RELATIVE ${CMAKE_SOURCE_DIR}/Tests Tests/*)
list(REMOVE_ITEM subjects Harness Fixtures)
foreach(subject IN LISTS subjects)
    # A folder with the file no-oracle tests what a Mac has not (docs/requirements/oracle.md §1).
    if(TQ_CONFIGURATION STREQUAL "oracle" AND EXISTS ${CMAKE_SOURCE_DIR}/Tests/${subject}/no-oracle)
        continue()
    endif()
    if(IS_DIRECTORY ${CMAKE_SOURCE_DIR}/Tests/${subject})
        tq_test(${subject} tests ${CMAKE_SOURCE_DIR}/Tests/${subject})
        if(TQ_CONFIGURATION STREQUAL "oracle")
            target_link_libraries(test-${subject} PRIVATE "-framework Foundation" "-framework CoreFoundation" objc)
        else()
            target_link_libraries(test-${subject} PRIVATE Foundation CoreFoundation)
        endif()
        if(subject STREQUAL "secure")
            target_compile_options(test-secure PRIVATE "-I${SSL_INCLUDE}")
            target_link_libraries(test-secure PRIVATE ${SSL_LIBRARY} ${CRYPTO_LIBRARY})
        endif()
    endif()
endforeach()
tq_test(self harness ${CMAKE_SOURCE_DIR}/Tests/Harness/self)
