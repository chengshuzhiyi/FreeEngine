#!/bin/sh
# CMake 是二进制版本号与发布包版本号的唯一来源。

# 从 CMakeLists.txt 读取项目版本（形如 0.5.25）
fk_project_version() (
  fk_version=$(sed -n 's/^project(FreeKill VERSION \([0-9][0-9.]*\)).*/\1/p' "$1/CMakeLists.txt") || exit 1
  if ! printf '%s\n' "$fk_version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    printf '[x] 无法读取有效的 CMake 项目版本：%s\n' "$1/CMakeLists.txt" >&2
    exit 1
  fi
  printf '%s\n' "$fk_version"
)

# 发布标签（v0.5.25）必须与源码版本（0.5.25）一致，避免打错包。
# 第二个参数可为空（手动触发且未指定标签时跳过校验）。
fk_check_release_tag() (
  [ -z "${2:-}" ] && exit 0
  if [ "${2#v}" != "$1" ]; then
    printf '[x] Release 标签 %s 与源码版本 v%s 不一致；请先更新 CMakeLists.txt。\n' "$2" "$1" >&2
    exit 1
  fi
)

# 打包后核验 fk_ver 中的版本号，确保打进去的是本次构建的产物。
#
# 说明：FreeKill 没有实现 --version 参数（main.cpp 直接透传 argv 给
# freekill_main，随后启动 GUI），因此无法通过运行程序取得版本。
# 改用构建期由 genfkver.sh 写入的 fk_ver（第一行即版本号），
# 它在运行时也会被 installFkAssets() 用来判断是否需要重新部署资源。
#
# $1 期望版本（不含 v 前缀）  $2 fk_ver 路径
fk_check_binary_version() (
  fk_expected=$1
  fk_ver_file=$2
  if [ ! -f "$fk_ver_file" ]; then
    printf '[x] 找不到版本文件：%s\n' "$fk_ver_file" >&2
    exit 1
  fi
  fk_actual=$(head -n 1 "$fk_ver_file" | tr -d '[:space:]' | sed 's/^v//')
  if [ "$fk_actual" != "$fk_expected" ]; then
    printf '[x] 打包内容版本 %s 与源码版本 %s 不一致，拒绝打包旧程序。\n' \
      "${fk_actual:-unknown}" "$fk_expected" >&2
    exit 1
  fi
  printf '[+] 已核验打包版本：v%s\n' "$fk_actual"
)
