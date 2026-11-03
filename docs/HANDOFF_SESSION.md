# PureAspectFrame AI 代理人接力交接摘要 (Handoff Summary)

> **使用方式**：直接將本文件全部內容複製貼給新的 AI 代理人對話，即可無縫接續介面與功能開發。

---

## 📌 1. 專案環境與規範 (Environment & Principles)
* **專案路徑**：`/Users/tcwang/Documents/PureAspectFrame`
* **目前分支**：`ui-refactor-editor-session`（最新 Commit：`e36c796`）
* **開發設備**：
  * 實體手機：iPhone 12 mini（UDID: `00008101-001259C61440001E`）
  * 模擬器：iPhone 18 Pro（`platform=iOS Simulator,name=iPhone 18 Pro`）
* **簽名團隊**：`DEVELOPMENT_TEAM = YQ96QH9M8W`，Bundle ID: `wangtc07.PureAspectFrame`
* **最高規範 (`.agents/AGENTS.md`)**：
  1. 嚴格遵守 TDD（紅燈測試 $\rightarrow$ 綠燈最小實作 $\rightarrow$ 重構），所有修改必須確認單元測試全綠。
  2. 原生 Apple 規範：採用 Liquid Glass 玻璃質感、標準 Safe Area，**全 App 嚴禁漸層背景**。
  3. 影像核心：CoreGraphics + CoreText，坐標系轉換需注意 CTM Flip，文字與圖片正向渲染。

---

## 🏗️ 2. 目前架構狀態 (Architecture State)
專案正處於**新舊編輯器切換與新排版引擎深化**階段：
* **核心資料模型**：`FrameDocument`、`LayerStack`（包含 `BorderRing`、`InfoBar`、`SplitLayer`、`PhotoLayer`）。
* **狀態管理**：`EditSession`（`@MainActor` `@Observable`），負責草稿管理、進入/確認/取消選項、即時計算 `displayedScene` 與 Undo/Redo 歷史。
* **排版與渲染**：
  * `FrameScene`：純值型別幾何排版計算（canvas、display、slices、infoFrames、allowedRange、hitTest）。
  * `FramePainter`：底層 CoreGraphics/CoreText 繪圖引擎，非同步背景繪製，無 UIKit 依賴。
  * `InfoBar`：線性積木（`[InfoBrick]`，含 `.spacer`）與結構化區域（`[InfoRegion]`，1~3 個區塊對應 center / leading-trailing / leading-center-trailing）雙向同步。

---

## ✅ 3. 本次對話已修復問題與完成進度 (Completed in Previous Session)

1. **圖片方向正向載入**：
   * 修復 EXIF Orientation 結合 CoreGraphics 上下文翻轉問題，根本解決相片載入旋轉 90 度的瑕疵。
2. **手勢控制與畫框縮放**：
   * 放大裁切時超出顯示框的部分呈現半透明預覽（Overcrop Dimming），讓使用者清晰掌握超出比例。
   * 雙擊畫框內部復原原始裁切比例（Reset Crop）。
   * 雙指從畫框外縮放可縮小整體畫框檢視（Canvas Scaling），不再死板固定滿版黑底。
3. **頂部導航按鈕避讓瀏海與系統資訊**：
   * 加上安全區域（Safe Area）及動態 Padding 避開實體機瀏海、動態島、時間日期欄重疊。
4. **資訊欄文字實心黑色方塊修復**：
   * 徹底移除舊有的 `context.fill(rect)` 佔位實心黑塊，全面導入 CoreText `CTLineDraw` 向量字體。
   * 自適應對比度：背景明暗動態切換純白與炭灰文字；結合長邊自適應縮小避免溢出重疊。
5. **還原雙區模擬資訊編輯器與全元素庫**：
   * **上方模擬區**：即時積木膠囊（支援左右拖曳微調排序、點擊或下拉移除），並與畫布預覽即時聯動。
   * **下方倉庫區**：完整補回原有元素（品牌標誌、相機機身、鏡頭型號、焦距、光圈、快門、ISO、拍攝參數、拍攝日期、自訂簽名、水印、間隔 Spacer），點選即可加入。
6. **測試與建置狀態**：
   * 單元測試 100% 通過（`FrameSceneTests`、`InfoBarBricksAndRenderingTests`、`UIWorkflowTests` 等）。
   * 實機版本與模擬器版本均已成功編譯並部署驗證。

---

## 🎯 4. 下一步介面與功能修正焦點 (Pending Focus for Next Agent)

1. **實體機介面視覺精細調整**：
   * 在實體機（iPhone 12 mini 等不同瀏海 / 動態島機型）上進一步檢驗頂部按鈕邊界、安全區域舒適度。
   * 檢驗放大時超出顯示框的半透明（Overcrop Dimming）在不同深淺背景下的辨識度與色彩層次。
2. **畫框手勢細節調校**：
   * 雙指縮放整體畫框檢視（Canvas Zoom Out）與照片內部裁切捏合（Photo Crop Pinch）的手勢衝突防誤觸與平滑動態阻尼。
   * 雙擊復原畫框的觸發區域手勢判定。
3. **資訊編輯器的深層自訂項目**：
   * 「自訂簽名」文字輸入彈窗或即時鍵盤輸入交互。
   * 「老鏡手動庫（ManualLens）」覆寫焦距、光圈、鏡頭名稱時的連動即時重繪。
4. **舊架構清理**：
   * 待新編輯器功能 100% 穩定且驗收無誤後，逐步清理舊版過渡檔案（如 Legacy 相關過期視圖）。

---

## 💻 5. 常用終端指令速查 (Commands Cheat Sheet)

* **單元測試**：
  ```bash
  xcodebuild test -scheme PureAspectFrame -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -quiet
  ```
* **模擬器建置與安裝**：
  ```bash
  xcodebuild -scheme PureAspectFrame -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -configuration Debug -derivedDataPath /tmp/PureAspectFrameBuild build -quiet
  xcrun simctl install booted /tmp/PureAspectFrameBuild/Build/Products/Debug-iphonesimulator/PureAspectFrame.app
  xcrun simctl launch booted wangtc07.PureAspectFrame
  ```
* **實體手機編譯與安裝 (iPhone 12 mini)**：
  ```bash
  # 建置 ARM64 實機版本
  xcodebuild -scheme PureAspectFrame -destination 'generic/platform=iOS' -allowProvisioningUpdates -configuration Debug -derivedDataPath /tmp/PureAspectFrameIPhoneBuild build -quiet
  
  # 安裝至手機（需保持手機螢幕解鎖）
  xcrun devicectl device install app --device 00008101-001259C61440001E /tmp/PureAspectFrameIPhoneBuild/Build/Products/Debug-iphoneos/PureAspectFrame.app
  ```
