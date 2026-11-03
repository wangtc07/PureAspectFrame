# 噪點效能基準 (grain_bench)

建置與執行（專案根目錄）:
```
cd ref/grain_bench
swiftc -O -o bench_base main.swift BaselineGrain.swift ../../PureAspectFrame/Models/Document/OutputSettings.swift
swiftc -O -DOPTIMIZED -o bench_opt main.swift BaselineGrain.swift ../../PureAspectFrame/Services/Export/FilmGrainEngine.swift ../../PureAspectFrame/Models/Document/OutputSettings.swift
cd ../.. && ./ref/grain_bench/bench_opt ref/grain_bench/out both
```
`BaselineGrain.swift` 為優化前程式碼（凍結）。測試圖：TestData/DSCF0100.jpg 縮至 6000x8000，以及 6000x1200 灰階漸變（上半連續、下半 11 階）。

## 結果（Apple Silicon 8 核, -O）
| case | stage | baseline(s) | optimized(s) | 輸出 |
|---|---|---|---|---|
| photo 6000x8000 default | grain | 10.89 | 2.57 | 逐位元組相同 |
| photo 6000x8000 strong | grain | 10.73 | 2.52 | 逐位元組相同 |
| gradient 6000x1200 default | grain | 1.63 | 0.35 | 逐位元組相同 |
| gradient 6000x1200 strong | grain | 1.66 | 0.37 | 逐位元組相同 |
| photo blend 0.5 | blend | 0.34 | 0.19 | 逐位元組相同 |
