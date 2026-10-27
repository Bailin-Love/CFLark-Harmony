import io
P = r"C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets"
lines = io.open(P, encoding="utf-8").read().split("\n")
for i in range(2585,2625): print(i+1, lines[i])
print("---- 2460-2530 ----")
for i in range(2459,2530): print(i+1, lines[i])
