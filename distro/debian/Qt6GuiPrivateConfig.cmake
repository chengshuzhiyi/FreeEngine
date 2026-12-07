# Minimal Qt6GuiPrivate config shim for Debian 13.
#
# Debian's qt6-base-private-dev ships the private headers but not the
# Qt6GuiPrivateConfig.cmake file (Arch's qt6-base does ship it). FreeKill's
# CMakeLists requires the GuiPrivate component for <rhi/qrhi.h>.
if(NOT TARGET Qt6::GuiPrivate)
  add_library(Qt6::GuiPrivate INTERFACE IMPORTED)
  set_target_properties(Qt6::GuiPrivate PROPERTIES
    INTERFACE_LINK_LIBRARIES "Qt6::Gui;Qt6::Core"
    INTERFACE_INCLUDE_DIRECTORIES
      "/usr/include/aarch64-linux-gnu/qt6;\
/usr/include/aarch64-linux-gnu/qt6/QtGui;\
/usr/include/aarch64-linux-gnu/qt6/QtGui/6.8.2;\
/usr/include/aarch64-linux-gnu/qt6/QtGui/6.8.2/QtGui;\
/usr/include/aarch64-linux-gnu/qt6/QtCore/6.8.2;\
/usr/include/aarch64-linux-gnu/qt6/QtCore/6.8.2/QtCore;\
/usr/include/x86_64-linux-gnu/qt6;\
/usr/include/x86_64-linux-gnu/qt6/QtGui;\
/usr/include/x86_64-linux-gnu/qt6/QtGui/6.8.2;\
/usr/include/x86_64-linux-gnu/qt6/QtGui/6.8.2/QtGui;\
/usr/include/x86_64-linux-gnu/qt6/QtCore/6.8.2;\
/usr/include/x86_64-linux-gnu/qt6/QtCore/6.8.2/QtCore")
endif()
