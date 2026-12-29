# Boost 1.88 groups locale.hpp alongside the nested locale headers.
set(locale_cmake "libs/locale/CMakeLists.txt")
file(READ "${locale_cmake}" contents)
set(old [=[include/boost/locale" PREFIX "headers"]=])
set(new [=[include/boost" PREFIX "headers"]=])
string(REPLACE "${old}" "${new}" updated "${contents}")
if(NOT contents STREQUAL updated)
    file(WRITE "${locale_cmake}" "${updated}")
endif()
