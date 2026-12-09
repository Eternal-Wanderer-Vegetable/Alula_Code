cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "auxiliary_close.cc"
  "hold_input.cc"
  "main.cc"
  "my_application.cc"
  "system_wide_keybindings.cc"
  "system_wide_portal.cc"
  "system_wide_x11.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# Add dependency libraries. Add any application-specific dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK)
pkg_check_modules(EGL REQUIRED IMPORTED_TARGET egl)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::EGL)
pkg_check_modules(X11 IMPORTED_TARGET x11)
if(X11_FOUND)
  target_compile_definitions(${BINARY_NAME} PRIVATE ALULA_X11_HOLD_INPUT)
  target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::X11)
endif()

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")
