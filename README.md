# 线答（lineack）

双线应答从机靶场：起停沿 → 七址认答/拒答 → 拉钟 → 字节窗读写 → 波形仿真 ∧ 综合无锁存。

- 前端：http://localhost:8080
- 接口：http://localhost:13080

```powershell
Set-Location D:\Asolo11\claude-workspace\lineack\source
docker compose up -d --build
```

观测台侧栏：双线总览 / 事务时间轴 / 认答与拉钟 / 寄存器映像 / 仿真对拍 / 综合净表 / 用例台 / 运行摘要。  
页面只渲染表格与纯文本，不展示原始结构数据。
