#!/usr/bin/env bash
# 打包发布用：需要 makensis（apt install nsis）和 python3。
# 用法：installer/build.sh <payload目录> <输出目录>
# payload 目录结构：
#   dwmapi.dll
#   ue4ss/UE4SS.dll, ue4ss/LICENSE, ue4ss/UE4SS-settings.ini, ue4ss/UE4SS_SDK_Backends/UE4SS.json
#   ue4ss/Mods/mods.txt, ue4ss/Mods/shared/UEHelpers/UEHelpers.lua
#   （UE4SS 来自 https://github.com/UE4SS-RE/RE-UE4SS/releases ，不提交进本仓库）
# 本仓库的 GemFilter/ 会自动复制到 payload/mod/。
set -euo pipefail
export LC_ALL=C.UTF-8
here="$(cd "$(dirname "$0")" && pwd)"
payload="$(cd "$1" && pwd)"; out="$(mkdir -p "$2" && cd "$2" && pwd)"
ver="$(sed -n 's/.*version *= *"\([^"]*\)".*/\1/p' "$here/../GemFilter/Scripts/config.lua" | head -1)"
rm -rf "$payload/mod" && mkdir -p "$payload/mod" && cp -r "$here/../GemFilter/." "$payload/mod/"
stage="$(mktemp -d)"
makensis -V2 -DPAYLOAD="$payload" -DOUTFILE="$stage/地渊珠宝匠仓库筛选模组_v$ver.exe" "$here/installer.nsi"
for f in 模组简介 更新说明; do
  printf '\xEF\xBB\xBF' > "$stage/${f}_v$ver.txt"
  sed 's/$/\r/' "$here/$f.txt" >> "$stage/${f}_v$ver.txt"
done
rm -f "$out/地渊珠宝匠仓库筛选模组_v$ver.zip"
# 用 Python 打 zip：中文文件名带 UTF-8 标记，Windows 资源管理器解压不乱码
python3 -c 'import sys,zipfile,pathlib
src=pathlib.Path(sys.argv[1]); z=zipfile.ZipFile(sys.argv[2],"w",zipfile.ZIP_DEFLATED)
[z.write(f,f.name) for f in sorted(src.iterdir())]; z.close()' "$stage" "$out/地渊珠宝匠仓库筛选模组_v$ver.zip"
rm -rf "$stage"
echo "$out/地渊珠宝匠仓库筛选模组_v$ver.zip"
