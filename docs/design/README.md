# 设计文档索引

这个目录用于存放项目设计、架构、技术方案和后续 PR 相关的设计说明。

## 文档

- [项目结构与现状](project-structure.md)：项目定位、用途、目录结构和关键模块说明。
- [工程规范](engineering-standards.md)：模块拆分、文件规模控制、PR 边界和文档同步要求。
- [模块化拆分设计](module-splitting-design.md)：当前单文件结构的模块化目标、目录方案、功能保留清单和拆分步骤。
- [内存压力展示与菜单栏配置设计](memory-pressure-display-design.md)：新增内存压力进度条、菜单栏展示开关、压力计算和测试方案。
- [测试规范](testing-guidelines.md)：测试分层、PR 最低测试要求、正确性和功能性验证标准。
- [测试报告模板](test-report-template.md)：PR 测试报告的推荐格式。

## 目录约定

- 稳定的项目背景、架构说明和模块边界放在本目录。
- 面向单个需求或 PR 的方案文档可以按功能建立独立 Markdown 文件。
- 图片、流程图等配套资源如数量较多，可在本目录下按主题建立子目录。
- 长期保存的测试报告建议放在 `docs/test-reports/`，并按日期和功能命名。

## 测试报告

- [2026-12-28 监控功能与原版菜单集成](../test-reports/2026-12-28-pr2-native-menu.md)
- [2026-06-07 模块化拆分](../test-reports/2026-06-07-module-splitting.md)
