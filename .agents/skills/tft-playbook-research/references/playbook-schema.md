# Curated Playbook Schema, Biases & Scoring Rubric

## 1. JSON Schema (`curated_playbooks.json`)

Each entry is an object decoded by both Swift `UserPlaybook` and Web `metaService.mjs`:

```json
{
  "id": "kebab-case-unique-id",
  "linkedCompId": "430001 | null",
  "title": "Tên giáo án tiếng Việt ngắn gọn, rõ chủ lực",
  "authorTag": "Nguồn tổng hợp + mốc hạng/Top4",
  "tier": "S+ | S | A+ / S+ Cap | A",
  "playstyle": "Fast 9 / 10 | Fast 8 Chuẩn | Reroll Cấp 6 | Reroll Cấp 7 | Linh Hoạt (Flex)",
  "patch": "19.1",
  "sources": ["Source 1", "Source 2", "Source 3"],
  "commitWhen": ["Điều kiện chốt bài cụ thể"],
  "avoidWhen": ["Bẫy cần né hoặc điều kiện không nên chơi"],
  "unlockSecrets": ["Cách mở khóa tướng ẩn nhanh & ít tốn máu nhất"],
  "positioningTips": ["Quy tắc đặt ô 4x7 tối ưu sát thương & chống khống chế"],
  "pivotRoutes": ["Đội hình thoát hiểm cùng khung đồ"],
  "carries": [
    { "unitApi": "DA_...", "unitNameVI": "...", "itemsVI": ["3 món ghép chuẩn"] }
  ],
  "carryItemsSummary": "Tóm tắt đồ ngắn gọn hiện trên Overlay",
  "generalNote": "Mô tả tổng quan giá trị thực chiến",
  "stages": [
    {
      "id": "unique-stage-id",
      "targetLevel": 4,
      "title": "Cấp 4",
      "stageHint": "2-1 → 2-4",
      "levelAction": "Hành động lên cấp sạch (không chứa [F]/[D])",
      "rollAction": "Ngưỡng roll hoặc giữ tiền",
      "rollTone": "hold | slow | allin",
      "unitApis": ["DA_..."],
      "positions": [{ "unitApi": "DA_...", "row": 0, "col": 3 }],
      "altOpeners": [{ "label": "...", "unitApis": [], "positions": [] }],
      "benchHoldApis": ["DA_..."],
      "itemHolders": [{ "holderApi": "DA_...", "forCarryNameVI": "...", "itemsVI": ["..."] }],
      "transitionInApis": ["DA_..."],
      "transitionOutApis": ["DA_..."],
      "checklist": ["Ghi chú hành động cụ thể ở giai đoạn này"]
    }
  ]
}
```

## 2. Known MetaTFT Raw Stat Traps to Filter

- **Emblem / Radiant Bias:** High winrate builds in raw clusters often feature uncraftable Spatula/Pan Emblems or Radiant items from lucky portals. Primary carry `carries[].itemsVI` MUST contain only craftable base-component combinations; mention Emblem spikes in `commitWhen` or `checklist`.
- **Duplicate Item Bias:** Stat aggregators occasionally rank 2x Sterak or 2x Gargoyle high due to small sample variance. Replace with balanced defensive/damage pairings unless mechanically mandatory.
- **Reroll Level Mislabeling:** 1-cost and 2-cost reroll clusters (`Kobuko`, etc.) get labeled `Reroll Cấp 6` because boards reach Level 6–8 late game. Explicitly instruct holding Lv.4 / slow-rolling Lv.5 in `levelAction`, `rollAction`, and `avoidWhen`.
- **Hidden Synergy / Mechanic Traps:**
  - *Jhin (Cổ Điển):* Converts bonus Attack Speed into AD — prefer pure AD/Crit (`Vô Cực Kiếm + Cung Xanh + Kiếm Tử Thần`) over Guinsoo.
  - *Malzahar (5 Phi Thường):* Has built-in MR shred and trait mana regen — prioritize `Kiếm Súng Hextech + Găng Bảo Thạch + Chùy Đoản Côn` to sustain Ekko and hit the 60,000 damage Baron threshold quickly, and never miss the 5 Mystical Instruments in shop.
  - *Smeech (Jazz 7v):* Fixed-timer cast — favor AD/bruiser sustain (`Sterak + Áo Choàng Bóng Tối + Quyền Năng Khổng Lồ`) over pure AS.
  - *Baron Nashor:* Occupies **2 board slots**; explicitly name which filler unit drops in the final stage.
  - *Vladimir (Cổ Điển):* Requires **exact 1 unit in rows 1–2** at combat end — note the 3-7 PvE / 4-1 1-round Gargoyle solo-frontline execution trick.
  - *Twisted Fate (Tango):* Buffs adjacent ally with AS + burn/wound — always place primary marksman (`Vayne`) directly beside TF on row 4 (`row: 3`).

## 3. 100-Point Validation Rubric (`Scripts/validate_playbooks.mjs`)

1. **Referential Integrity (25 pts):** 100% valid `unitApi`, valid craftable `itemsVI`, valid `4x7` collision-free hex coordinates, 0 hotkey leaks (`[F]`/`[D]`/`Bấm F`/`Bấm D`), 0 Emblem/Radiant bias on primary builds.
2. **Multi-Source Triangulation (15 pts):** >= 3 verified independent sources.
3. **Unlock Mechanics Depth (20 pts):** >= 3 concrete unlock/mechanic tips (`unlockSecrets`).
4. **Stage & Positioning Completeness (20 pts):** >= 4 chronological stages, each with `itemHolders`, `checklist`, and >= 4 placed hex units, plus >= 2 `positioningTips`.
5. **Decision Actionability (20 pts):** >= 2 `commitWhen`, >= 2 `avoidWhen`, and >= 2 `pivotRoutes`.
