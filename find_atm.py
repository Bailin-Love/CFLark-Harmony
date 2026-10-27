import io
P = r"C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets"
lines = io.open(P, encoding="utf-8").read().split("\n")
for i,l in enumerate(lines):
    if "applyThemeMode" in l:
        print(i+1, l)
