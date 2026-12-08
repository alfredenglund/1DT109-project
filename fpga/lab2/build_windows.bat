@echo off
REM Rebuilds the lab 2 MatMul project OUTSIDE Dropbox.
REM Dropbox locks files mid-write and fails Vivado builds.
set VIVADO=C:\AMDDesignTools\2025.2\Vivado\bin\vivado.bat
set SRC=%~dp0
set BUILD=C:\vivado-work\lab2
if not exist "%BUILD%" mkdir "%BUILD%"
pushd "%BUILD%"
"%VIVADO%" -mode batch -source "%SRC%lab2_matmul.tcl" -tclargs --origin_dir "%SRC:\=/%"
popd
