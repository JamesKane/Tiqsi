# SPDX-License-Identifier: BSD-2-Clause
#
# The two libraries and their tests, in one configuration (docs/designs/build-and-harness.md §2).
# tools/dev calls it; TQ_CONFIGURATION is oracle, macho or elf.
cmake_minimum_required(VERSION 3.25)
# C++ is for tests alone: an exception must pass its frames (docs/lld/exceptions.md §6).
project(Tiqsi VERSION 0.1 LANGUAGES C OBJC CXX OBJCXX)

set(TQ_CONFIGURATION "" CACHE STRING "oracle, macho or elf")
if(NOT TQ_CONFIGURATION MATCHES "^(oracle|macho|elf)$")
    message(FATAL_ERROR "TQ_CONFIGURATION is oracle, macho or elf")
endif()
set(CLAIMS ${CMAKE_SOURCE_DIR}/tools/exports/claims.tsv)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${CLAIMS})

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
endif()

# ---- The libraries

if(NOT TQ_CONFIGURATION STREQUAL "oracle")
    file(GLOB CF_SOURCES CONFIGURE_DEPENDS Sources/CoreFoundation/*.c Sources/CoreFoundation/*.m)
    file(GLOB FOUNDATION_SOURCES CONFIGURE_DEPENDS Sources/Foundation/*.c Sources/Foundation/*.m)
    add_library(CoreFoundation SHARED ${CF_SOURCES})
    add_library(Foundation SHARED ${FOUNDATION_SOURCES})
    foreach(library CoreFoundation Foundation)
        target_include_directories(${library} PUBLIC Headers)
        target_link_libraries(${library} PUBLIC tq_system)
        target_compile_options(${library} PRIVATE -fvisibility=hidden)
    endforeach()
    target_link_libraries(Foundation PUBLIC CoreFoundation)

    if(TQ_CONFIGURATION STREQUAL "macho")
        # Found by path in the build. The names that programs have in their load commands are given at the
        # install, since dyld would take those from Apple's own here.
        set_target_properties(CoreFoundation Foundation PROPERTIES FRAMEWORK TRUE FRAMEWORK_VERSION A)

        # What one library exports for another (docs/designs/build-and-harness.md §3).
        foreach(library CoreFoundation Foundation)
            file(STRINGS ${CLAIMS} lines REGEX "\t${library}\t[a-z-]+\t(objc|CoreFoundation)$")
            set(symbols "")
            foreach(line IN LISTS lines)
                string(REGEX MATCH "^[^\t]+" symbol "${line}")
                if(NOT line MATCHES "\t${library}$")
                    string(APPEND symbols "${symbol}\n")
                endif()
            endforeach()
            set(list ${CMAKE_BINARY_DIR}/${library}.reexports)
            file(CONFIGURE OUTPUT ${list} CONTENT "${symbols}" @ONLY)
            target_link_options(${library} PRIVATE "LINKER:-reexported_symbols_list,${list}")
            set_property(TARGET ${library} APPEND PROPERTY LINK_DEPENDS ${list})
        endforeach()
        target_link_options(CoreFoundation PRIVATE
            "LINKER:-alias,_OBJC_CLASS_$_TqCFConstantString,___CFConstantStringClassReference")
    else()
        # A toolchain's own CoreFoundation may be in the same process, so the files are named for us.
        set_target_properties(CoreFoundation PROPERTIES OUTPUT_NAME TiqsiCoreFoundation VERSION 0.1 SOVERSION 0)
        set_target_properties(Foundation PROPERTIES OUTPUT_NAME TiqsiFoundation VERSION 0.1 SOVERSION 0)
        target_link_options(CoreFoundation PRIVATE
            "LINKER:--defsym=__CFConstantStringClassReference=._OBJC_CLASS_TqCFConstantString")
        target_link_options(CoreFoundation PRIVATE LINKER:-z,defs)
        target_link_libraries(CoreFoundation PRIVATE m ${CMAKE_DL_LIBS})
        target_link_options(Foundation PRIVATE LINKER:-z,defs)
    endif()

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

string(TOUPPER ${TQ_CONFIGURATION} configuration_name)
function(tq_test subject output)
    file(GLOB sources CONFIGURE_DEPENDS ${ARGN}/*.c ${ARGN}/*.m ${ARGN}/*.cc ${ARGN}/*.mm)
    add_executable(test-${subject} ${sources} Tests/Harness/tq.c)
    set_target_properties(test-${subject} PROPERTIES
        OUTPUT_NAME ${subject} RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/${output})
    target_compile_definitions(test-${subject} PRIVATE
        TQ_CONFIGURATION=TQ_${configuration_name} TQ_SUBJECT="${subject}")
    target_link_libraries(test-${subject} PRIVATE m)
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
    endif()
endforeach()
tq_test(self harness ${CMAKE_SOURCE_DIR}/Tests/Harness/self)
