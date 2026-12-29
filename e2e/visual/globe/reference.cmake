# Add the reference executable to an unmodified MapLibre Native checkout.
if(CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR)
    function(add_globe_reference)
        add_executable(globe-reference "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/reference.cpp")
        target_link_libraries(globe-reference PRIVATE mbgl-compiler-options mbgl-core)
    endfunction()
    cmake_language(DEFER CALL add_globe_reference)
endif()
