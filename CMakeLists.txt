cmake_minimum_required(VERSION 3.21)
project(spin LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Widgets Network Qml Quick QuickControls2 DBus Multimedia Test)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB spin_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM spin_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(spin_core STATIC ${spin_sources})
target_include_directories(spin_core PUBLIC src)
target_link_libraries(spin_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Widgets Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus Qt6::Multimedia)
target_compile_options(spin_core PUBLIC -Wall -Wextra)

add_executable(spin src/main.cpp src/resources.qrc)
target_link_libraries(spin PRIVATE spin_core)

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
add_executable(spin_tests tests/spin_tests.cpp src/resources.qrc)
target_link_libraries(spin_tests PRIVATE spin_core Qt6::Test)
add_test(NAME spin_tests COMMAND spin_tests)
set_tests_properties(spin_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS spin RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/spin.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/spin.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/spin)
