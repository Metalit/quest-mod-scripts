include_guard(GLOBAL)

# Gets the value of an array (at the path given the extra arguments) from the json stored in json_variable
function(_loader_json_array output json_variable)
    set(_values)
    string(JSON _type ERROR_VARIABLE _error TYPE "${${json_variable}}" ${ARGN})

    if(NOT _error AND _type STREQUAL "ARRAY")
        string(JSON _length LENGTH "${${json_variable}}" ${ARGN})

        if(_length GREATER 0)
            math(EXPR _last "${_length} - 1")

            foreach(_index RANGE 0 ${_last})
                string(JSON _value GET "${${json_variable}}" ${ARGN} ${_index})
                list(APPEND _values "${_value}")
            endforeach()
        endif()
    endif()

    set("${output}" "${_values}" PARENT_SCOPE)
endfunction()

# Converts everything in the extra arguments to absolute paths, assuming they are relative to the CMake source dir
function(_loader_absolute_paths output)
    set(_paths)

    foreach(_path IN LISTS ARGN)
        if(NOT _path STREQUAL "")
            get_filename_component(_absolute "${_path}" ABSOLUTE BASE_DIR "${CMAKE_SOURCE_DIR}")
            list(APPEND _paths "${_absolute}")
        endif()
    endforeach()

    set("${output}" "${_paths}" PARENT_SCOPE)
endfunction()

# Find the NDK and use its CMake toolchain file
function(apply_ndk_toolchain)
    if(DEFINED CMAKE_TOOLCHAIN_FILE)
        message(STATUS "Using existing toolchain file: ${CMAKE_TOOLCHAIN_FILE}")
        return()
    endif()

    if(EXISTS "${CMAKE_SOURCE_DIR}/ndkpath.txt")
        file(STRINGS "${CMAKE_SOURCE_DIR}/ndkpath.txt" _ndk_path LIMIT_COUNT 1)
    elseif(DEFINED ENV{ANDROID_NDK_HOME})
        set(_ndk_path "$ENV{ANDROID_NDK_HOME}")
    else()
        message(FATAL_ERROR "No Android NDK found; run 'qpm2 ndk resolve -d' or set ANDROID_NDK_HOME")
    endif()

    file(TO_CMAKE_PATH "${_ndk_path}" _ndk_path)
    message(STATUS "Using NDK: ${_ndk_path}")
    set(CMAKE_TOOLCHAIN_FILE "${_ndk_path}/build/cmake/android.toolchain.cmake" PARENT_SCOPE)
endfunction()

# Reads mod ID and version from qpm2.json
function(read_mod_info id_output version_output)
    file(READ "${CMAKE_SOURCE_DIR}/qpm2.json" _package_config)

    string(JSON _mod_id GET "${_package_config}" id)
    set("${id_output}" "${_mod_id}" PARENT_SCOPE)

    string(JSON _mod_version GET "${_package_config}" version)
    set("${version_output}" "${_mod_version}" PARENT_SCOPE)

    message(STATUS "Configuring mod: ${_mod_id} v${_mod_version}")
endfunction()

# Applies the QPM2 toolchain file configuration to the specified target
function(apply_qpm_toolchain target)
    if(NOT TARGET "${target}")
        message(FATAL_ERROR "apply_qpm_toolchain: '${target}' is not a CMake target")
    endif()

    file(READ "${CMAKE_SOURCE_DIR}/qpm2.json" _package_config)

    if(DEFINED QPM_TOOLCHAIN_DATA_FILE)
        set(_toolchain_file "${QPM_TOOLCHAIN_DATA_FILE}")
    else()
        string(JSON _toolchain_out ERROR_VARIABLE _toolchain_out_error GET "${_package_config}" workspace toolchainOut)

        if(_toolchain_out_error OR _toolchain_out STREQUAL "")
            set(_toolchain_out "toolchain.json")
        endif()

        get_filename_component(_toolchain_file "${_toolchain_out}" ABSOLUTE BASE_DIR "${CMAKE_SOURCE_DIR}")
    endif()

    if(NOT EXISTS "${_toolchain_file}")
        message(FATAL_ERROR "QPM toolchain file not found: ${_toolchain_file}; run 'qpm2 restore' first")
    endif()

    # Reconfigure when qpm2.json or the generated toolchain changes
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${_toolchain_file}" "${CMAKE_SOURCE_DIR}/qpm2.json")

    file(READ "${_toolchain_file}" QPM_TOOLCHAIN_JSON)

    # Get restored package info:
    # Base include path for all packages
    string(JSON _include_dir ERROR_VARIABLE _include_dir_error GET "${QPM_TOOLCHAIN_JSON}" includeDir)

    if(_include_dir_error)
        message(FATAL_ERROR "QPM toolchain file has no valid includeDir: ${_toolchain_file}")
    endif()

    get_filename_component(_include_root "${_include_dir}" ABSOLUTE BASE_DIR "${CMAKE_SOURCE_DIR}")
    target_include_directories("${target}" PRIVATE "${_include_root}")

    # Specifically added include paths
    _loader_json_array(_include_paths QPM_TOOLCHAIN_JSON compileOptions includePaths)
    _loader_absolute_paths(_include_paths ${_include_paths})
    target_include_directories("${target}" PRIVATE ${_include_paths})

    # Specifically added system includes
    _loader_json_array(_system_includes QPM_TOOLCHAIN_JSON compileOptions systemIncludes)
    _loader_absolute_paths(_system_includes ${_system_includes})

    if(_system_includes)
        target_include_directories("${target}" SYSTEM PRIVATE ${_system_includes})
    endif()

    # Extra C flags
    _loader_json_array(_c_flags QPM_TOOLCHAIN_JSON compileOptions cFlags)

    foreach(_flag IN LISTS _c_flags)
        target_compile_options("${target}" PRIVATE "$<$<COMPILE_LANGUAGE:C>:${_flag}>")
    endforeach()

    # Extra C++ flags
    _loader_json_array(_cpp_flags QPM_TOOLCHAIN_JSON compileOptions cppFlags)

    foreach(_flag IN LISTS _cpp_flags)
        target_compile_options("${target}" PRIVATE "$<$<COMPILE_LANGUAGE:CXX>:${_flag}>")
    endforeach()

    # Binaries that need to be linked to
    string(JSON _linked_type ERROR_VARIABLE _linked_error TYPE "${QPM_TOOLCHAIN_JSON}" linkedBinaries)

    if(NOT _linked_error AND _linked_type STREQUAL "OBJECT")
        string(JSON _linked_json GET "${QPM_TOOLCHAIN_JSON}" linkedBinaries)
        string(JSON _package_count LENGTH "${_linked_json}")

        if(_package_count GREATER 0)
            math(EXPR _last_package "${_package_count} - 1")

            foreach(_index RANGE 0 ${_last_package})
                string(JSON _package_name MEMBER "${_linked_json}" ${_index})
                _loader_json_array(_binaries _linked_json "${_package_name}")
                _loader_absolute_paths(_binaries ${_binaries})

                if(_binaries)
                    target_link_libraries("${target}" PRIVATE ${_binaries})
                endif()
            endforeach()
        endif()
    endif()
endfunction()

# Adds the extra definitions passed to the build script to the specified target
function(apply_build_definitions target)
    if(NOT TARGET "${target}")
        message(FATAL_ERROR "apply_build_definitions: '${target}' is not a CMake target")
    endif()

    get_cmake_property(_variables VARIABLES)

    foreach(_variable IN LISTS _variables)
        # build.py CMAKE_DEFINE_PREFIX
        if(_variable MATCHES "^_bs_build_def_(.+)$")
            set(_definition "${CMAKE_MATCH_1}=${${_variable}}")
            target_compile_definitions("${target}" PRIVATE "${_definition}")
            message(STATUS "Added definition: ${_definition}")
        endif()
    endforeach()
endfunction()
