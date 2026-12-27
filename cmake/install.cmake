# SPDX-License-Identifier: BSD-2-Clause
#
# What is installed (docs/designs/build-and-harness.md §9).

set(FILES ${CMAKE_SOURCE_DIR}/cmake/install)
if(TQ_CONFIGURATION STREQUAL "macho")
    set(FRAMEWORKS System/Library/Frameworks)
    install(TARGETS CoreFoundation Foundation FRAMEWORK DESTINATION ${FRAMEWORKS})
    find_program(TAPI tapi HINTS /Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin)
    foreach(library CoreFoundation Foundation)
        get_target_property(version ${library} FRAMEWORK_VERSION)
        set(framework ${FRAMEWORKS}/${library}.framework)
        install(DIRECTORY Headers/${library}/ DESTINATION ${framework}/Versions/${version}/Headers FILES_MATCHING PATTERN "*.h")
        install(FILES ${FILES}/${library}.framework.modulemap DESTINATION ${framework}/Versions/${version}/Modules
            RENAME module.modulemap)
        # The names beside Versions, and the stub, which is read from what was installed.
        install(CODE "
            set(folder \"\$ENV{DESTDIR}\${CMAKE_INSTALL_PREFIX}/${framework}\")
            file(CREATE_LINK Versions/Current/Headers \"\${folder}/Headers\" SYMBOLIC)
            file(CREATE_LINK Versions/Current/Modules \"\${folder}/Modules\" SYMBOLIC)
            if(NOT \"${TAPI}\" MATCHES NOTFOUND)
                execute_process(COMMAND ${TAPI} stubify \"\${folder}/Versions/${version}/${library}\"
                    -o \"\${folder}/Versions/${version}/${library}.tbd\" COMMAND_ERROR_IS_FATAL ANY)
                file(CREATE_LINK Versions/Current/${library}.tbd \"\${folder}/${library}.tbd\" SYMBOLIC)
            endif()")
    endforeach()
    install(DIRECTORY Headers/Kit DESTINATION usr/include)
else()
    include(GNUInstallDirs)
    # The two are beside each other, wherever that is.
    set_target_properties(CoreFoundation Foundation PROPERTIES INSTALL_RPATH "$ORIGIN")
    install(TARGETS CoreFoundation Foundation LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR})
    install(DIRECTORY Headers/CoreFoundation Headers/Foundation Headers/Kit DESTINATION ${CMAKE_INSTALL_INCLUDEDIR})
    install(FILES ${FILES}/CoreFoundation.modulemap DESTINATION ${CMAKE_INSTALL_INCLUDEDIR}/CoreFoundation RENAME module.modulemap)
    get_filename_component(OBJC_LIBRARY_DIR ${OBJC_LIBRARY} DIRECTORY)
    if(CMAKE_SYSTEM_NAME STREQUAL "FreeBSD")
        set(pkgconfig libdata/pkgconfig)
    else()
        set(pkgconfig ${CMAKE_INSTALL_LIBDIR}/pkgconfig)
    endif()
    foreach(name tiqsi-corefoundation tiqsi-foundation)
        configure_file(${FILES}/${name}.pc.in ${name}.pc @ONLY)
        install(FILES ${CMAKE_BINARY_DIR}/${name}.pc DESTINATION ${pkgconfig})
    endforeach()
endif()
