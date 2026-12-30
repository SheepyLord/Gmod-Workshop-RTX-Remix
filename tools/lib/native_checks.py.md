# native_checks.py

The C++ part of [`check.py`](../check.py.md). For each test CTest has registered it finds the programs and libraries its command names, their
sources and headers (`ninja -t inputs`, `ninja -t deps`) and the scripts it runs. A script test whose command names none finds them itself:
then it is every one whose file name the script mentions. `run` builds exactly those programs with Ninja and starts
those tests with CTest. It uses the build folder of [`build.ps1`](../build.ps1.md) `-Config Release` and configures it with the same CMake call
when there is none, or when the last build there was a release rehearsal.
