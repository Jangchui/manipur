# Decisions Log, Research Findings & Regulatory Compliance Register

**Project:** Manipur Super-App (Working Name — TBC)  
**Baseline Date:** 19 December 2026  
**Source Inputs:**
- [manipur_super_app_execution_blueprint.pdf](../manipur_super_app_execution_blueprint.pdf) (Primary engineering & execution baseline, 17 Dec 2026)
- [deep-research-report.md](../deep-research-report.md) (Market, UX, and pilot context)
- Late-2026 legal/regulatory, technical, and market verification (summarized below)

> [!IMPORTANT]
> **Action Required Before Public Launch:** Items marked **`[ASSUMPTION — CONFIRM]`** represent senior-lead defaults adopted so design and engineering can proceed immediately. Confirm or override them before Sprint 1 / licensing submission. This document is an engineering and planning register, **not** legal, tax, insurance, or investment advice.

---

## 1. Locked Baseline Decisions & Open Confirmations

| # | Area | Adopted Baseline (Default) | Status | Owner / Next Action |
|---|---|---|---|---|
| D-01 | Product model | One shared platform with 4 interfaces (Customer, Provider, Merchant, Admin/Ops) and 3 service domains (Ride, Food, Parcel) | LOCKED | Blueprint p. 2–3 |
| D-02 | Launch sequence | **Ride-hailing first** in one Imphal zone; Food & Parcel architected in backend/DB but gated behind feature flags | LOCKED | Blueprint p. 12 |
| D-03 | Legal entity & GST | Private Limited / LLP registered in Manipur (or India) with GST registration | `[ASSUMPTION — CONFIRM]` | Founder to provide CIN, GSTIN, turnover status |
| D-04 | Working brand / app ID | Placeholder `manipur.superapp` / `Manipur Super-App` | `[ASSUMPTION — CONFIRM]` | Founder to finalize brand, domain, Play Store name, DLT header |
| D-05 | Budget & runway | **₹54–100 lakh** indicative 6–9 month build & pilot (Blueprint baseline; excludes major deposits/taxes/working capital) | `[ASSUMPTION — CONFIRM]` | Founder to confirm cap & funding source |
| D-06 | Timeline | **24-week build + controlled pilot** (4 wks discovery/concierge, 2 wks design, 3 wks foundation, 7 wks build, 3 wks beta, 5 wks pilot) | `[ASSUMPTION — CONFIRM]` | Confirm against DPDP deadline (13 May 2027) |
| D-07 | Team model | Lean core team (10–14 roles or combined roles/contractors); local Manipur field & ops team | `[ASSUMPTION — CONFIRM]` | Confirm headcount vs solo/small build |
| D-08 | Imphal pilot zone | Core Imphal East & Imphal West high-density corridor (Paona Bazar, Thangal Bazar, Kangla, RIMS, Airport, MU Canchipur — to be geofenced after discovery) | `[ASSUMPTION — CONFIRM]` | Validate via Phase 0 interviews & concierge MVP |
| D-09 | Launch vehicle categories | Auto-rickshaw, e-rickshaw, hatchback/sedan cab; **bike taxi gated by flag** pending written state permit confirmation | `[ASSUMPTION — CONFIRM]` | Confirm with Directorate of Transport, Manipur |
| D-10 | Languages & scripts (v1) | English + Meitei/Manipuri (**Meitei Mayek** with bundled `Noto Sans Meetei Mayek`; architecture supports Bengali-script Manipuri toggle & Phase 2 hill languages) | `[ASSUMPTION — CONFIRM]` | Confirm 2-way vs 3-way script toggle & hire native reviewer |
| D-11 | Assisted / voice UX | Pre-recorded Manipuri audio prompts + human phone-booking line (broadband-backed ops desk); ASR/TTS deferred | LOCKED | Practical given Manipuri ASR maturity |
| D-12 | Pricing & commission | Configurable rule engine; **≤20% commission ceiling** on own-vehicle rides (MVAG 2025 ≥80% driver share); pilot hypothesis 0–15% | `[ASSUMPTION — CONFIRM]` | Validate with CA & local driver unions |
| D-13 | Payments | **Cash + UPI/digital** via RBI-authorized Payment Aggregator adapter; **no custom wallet** in v1 | LOCKED | Check PA turnover underwriting (₹40L GSTR-3B hurdle) |
| D-14 | Cash commission settlement | Daily/threshold-based UPI settlement by driver with configurable negative-balance limit before auto-pause | `[ASSUMPTION — CONFIRM]` | Confirm limit & grace period |
| D-15 | Control room & shutdown resilience | Broadband-backed ops desk, phone-assisted booking into the **same backend DB**, SMS fallback, one-click zone pause | LOCKED | Essential given recurring mobile data bans |
| D-16 | SOS handling | Staffed ops escalation + instant dial handoff to **112**; **never show SOS button until staffed & tested** | LOCKED | Blueprint p. 10 |
| D-17 | Mobile stack | **Flutter** (Android first; shared Dart monorepo packages for Customer, Provider, Merchant apps) | LOCKED | Blueprint p. 5, 18 |
| D-18 | Web & backend stack | **Next.js / React** (Admin/Ops), **NestJS / TypeScript** modular monolith, **PostgreSQL + PostGIS**, **Redis**, **BullMQ**, **S3-compatible private storage** | LOCKED | Blueprint p. 5–6, 18 |
| D-19 | Hosting region | **India region** (e.g., AWS `ap-south-1` Mumbai or equivalent managed cloud) | LOCKED | DPDP/CERT-In alignment & low latency |
| D-20 | Maps & routing | Provider-agnostic `GeoAdapter` interface (OSM-derived fallback + licensed provider: Google Maps India-billed or Ola Maps) | `[ASSUMPTION — CONFIRM]` | Select primary paid API after tile/cache licence check |
| D-21 | OTP provider | Pluggable `SmsAdapter` with TRAI DLT-registered Indian CPaaS (e.g., MSG91/Kaleyra) + optional WhatsApp/voice fallback | `[ASSUMPTION — CONFIRM]` | Initiate DLT registration in Week 1 |
| D-22 | Community neutrality | Neutral, inclusive brand & UI ready for valley **and** hill districts in Phase 2+ | `[ASSUMPTION — CONFIRM]` | Review brand, icons, and copy with multi-community advisors |

---

## 2. Verified Late-2026 Research Updates (Corrections to Source Docs)

### 2.1 Manipur & Central Motor Vehicle Aggregator Rules
- **Manipur Motor Vehicles Aggregator Rules (approved Nov 2026):** Manipur Cabinet approved state aggregator rules and **slashed the aggregator licence fee from ₹5 lakh to ₹50,000** to encourage local entrepreneurs/startups. Reported provisions include driver police verification, vehicle fitness/commercial permits, regulated transparent fares, **driver health insurance (up to ₹1 lakh)**, and **term life insurance (up to ₹3 lakh)**.
- **Central MVAG 2025 (issued 1 July 2025):** Establishes the national template:
  - **Driver fare share:** Minimum **80%** of fare (driver-owned vehicle) or **60%** (aggregator-owned fleet).
  - **Dynamic pricing:** Floor of **0.5× base fare**; ceiling of **2.0× base fare** (no arbitrary surge).
  - **Cancellation penalty:** Symmetric **10% capped at ₹100** for unjustified rider/driver cancellations with enumerated valid reasons.
  - **Insurance:** Compulsory **₹5 lakh passenger travel insurance** per trip; driver **₹5 lakh health** and **₹10 lakh term life** insurance *(reconcile delta vs Manipur's ₹1L/₹3L figures with Directorate of Transport)*.
  - **Operations:** 5-year renewable licence, **40-hour driver induction training**, quarterly refresher for bottom 5th-percentile ratings, **24×7 control room**, **Grievance Officer** with 3-day SLA, EV/accessibility provisions.
  - **Bike taxis:** Formally recognized centrally (including non-transport motorcycles subject to state approval), **must verify Manipur's written stance before onboarding white-plate two-wheelers**.
- **Correction to Research Report:** The research report treated 20% commission as a baseline default. Under MVAG 2025, 20% is the **legal ceiling** on own-vehicle fares — incentives, taxes, and payment fees cannot push driver net share below statutory minimums without compliant structure.

### 2.2 GST Section 9(5) & TCS — Critical Late-2026 Update
- **Notification No. 09/2026-Central Tax (Rate) (dated 27 Oct 2026, effective 1 Nov 2026):** Revises the Sept 2025 (56th GST Council) local-delivery rule.
  - **Ride-hailing (passenger transport):** **Section 9(5)** deemed supplier — platform pays **5% GST (no ITC)** or 12% (with ITC). *Exempt from Section 52 TCS.*
  - **Restaurant food delivery:** **Section 9(5)** deemed supplier — platform pays **5% GST (no ITC)**. *Exempt from Section 52 TCS.*
  - **Delivery services (other than postal/courier) via unregistered gig riders:** **Section 9(5)** deemed supplier — platform pays **5% GST (no ITC)** in cash (reported in GSTR-3B Table 3.1.1 & GSTR-1 Table 15).
  - **General retail/shop merchandise (future):** **Section 52 TCS at 0.5%** (0.25% CGST + 0.25% SGST intra-state / 0.5% IGST inter-state).
- **Correction to Research Report:** The research report mentions only *"18% GST on commission"*. The system's tax engine and ledger **must** support **Section 9(5) deemed-supplier tax**, **platform commission GST (18% if applicable on fee)**, and **Section 52 TCS (0.5%)** as separate immutable line items.

### 2.3 FSSAI E-Commerce Food Business Licensing
- E-commerce FBOs / food aggregators **must hold an FSSAI Central License** regardless of turnover (**₹7,500/year** or **₹37,500 for 5 years** via FoSCoS).
- Must verify & publicly display each listed restaurant's valid FSSAI licence/registration and file **Form D-1 annual return**.

### 2.4 DPDP Act, 2023 & DPDP Rules, 2025 Timeline
- **Phase 1 (in force since 13 Nov 2025):** Data Protection Board of India (DPBI) & foundational definitions.
- **Phase 2 (in force since 13 Nov 2026):** Consent Manager registration framework live.
- **Phase 3 (FULL COMPLIANCE DEADLINE: 13 May 2027):** Standalone multilingual privacy notices, explicit consent, Data Principal rights (access, correction, erasure, grievance ≤90 days), verifiable parental consent for minors, security safeguards, two-step breach notification, and penalty powers up to **₹250 crore**.
- **Schedule Impact:** Full compliance hits **~5 months from 19 Dec 2026** — build DPDP privacy-by-design (consent records, deletion/anonymization workflows, breach logging) **into Core MVP from Sprint 1**, not as a post-pilot patch.

### 2.5 Payments (RBI PA Master Directions)
- Marketplace split solutions (**Razorpay Route**, **Cashfree Easy Split**) legally avoid unlicensed nodal pooling, **but** strict underwriting now often requires **₹40 lakh+ domestic turnover (GSTR-3B)** plus full sub-merchant KYB/PAN verification (and Section 194-O awareness).
- **Mitigation:** Build behind a `PaymentProviderAdapter` and confirm PA onboarding eligibility in **Week 1** so payment approval does not block launch.

### 2.6 Local Manipur Competition (Correction)
- **Food Delivery:** **Swiggy** and **Zomato** already operate in Imphal alongside local/regional apps (**Taste of Imphal**, **Entiremart**, **FoodWifi / Hummingbird**). Food differentiation must rest on **reliable logistics, lower fair fees, local cuisines/small kitchens, and Manipuri UX/support** — not "first-mover" assumptions.
- **Ride-Hailing:** **Rapido** operates in regional Northeast cities; **Ola/Uber** remain intermittent against local auto/taxi syndicates. Strong local union partnership, landmark accuracy, transparent fares, and staffed support are the moat.

### 2.7 Connectivity, Shutdowns & Script Reality
- **Recurring Internet Shutdowns (2024–2026):** Manipur has experienced repeated **48-hour to 5-day mobile data & VPN bans** across Imphal East/West, Bishnupur, Thoubal, Kakching, and Kangpokpi, while fixed broadband occasionally remained operational.
  - **Architecture requirement:** Phone-assisted booking into the live backend from a broadband ops desk, graceful offline/SMS fallback, and instant admin **zone pause / curfew banner** controls.
- **Manipuri Script Split:** Older Android devices (≤9/10) often lack system fonts for **Meitei Mayek** (`U+ABC0–U+ABFF`, `U+AAE0–U+AAFF`), causing tofu boxes (`□`). Bundle **`Noto Sans Meetei Mayek`** (and **`Noto Sans Bengali`** if supporting Bengali script toggle).

### 2.8 TRAI DLT & Mapping Infrastructure
- **SMS OTP:** Mandatory **TRAI DLT Principal Entity registration** (~**₹5,000 + 18% GST = ₹5,900**), Sender Header, and pre-approved OTP/alert templates before sending any SMS in India (~₹0.11–0.25/SMS + ₹0.025 scrubbing + GST).
- **Maps:** Google Maps India-billed pricing offers ~70k free core events/month/SKU with reduced INR rates; Ola Maps (Krutrim Cloud) offers generous free/lower-cost startup tiers; Mappls is enterprise-quote only. Verify **offline tile-caching licence terms** before storing map tiles on device.

---

## 3. Master Regulatory Compliance Register (Template to Populate in Phase 0)

Do **not** activate a service domain or zone until every row marked **`Launch Gate = YES`** for that service has verified evidence on file.

| ID | Area | Legal / Regulatory Source | Service(s) | Authority | Key Requirement | Launch Gate | Current Status | Owner | Renewal / Review |
|---|---|---|---|---|---|---|---|---|---|
| REG-01 | Entity & Tax | Companies Act / LLP Act; CGST Act | All | MCA / CBIC | Incorporation, PAN, TAN, Manipur GSTIN (ECO registration) | YES | `PENDING` | Founder / CA | Annual |
| REG-02 | Transport Aggregator | MV Act 1988; MVAG 2025; Manipur MV Aggregator Rules (Nov 2026) | Ride | Directorate of Transport, Manipur | Written clarification on gazette rules, ₹50,000 licence fee, surety/bond, 5-yr validity, fare bands, bike taxi rule | YES (Ride) | `PENDING` | Legal / Ops | 5 yrs / check annual |
| REG-03 | Driver & Vehicle Eligibility | MV Act; Manipur Transport Rules | Ride, Parcel | MVD / Manipur Police | DL, RC, commercial permit (unless white-plate notified), fitness, PUCC, 3P motor insurance, police clearance | YES (Ride) | `PENDING` | Ops Lead | Per doc expiry |
| REG-04 | Driver & Passenger Insurance | MVAG 2025 / Manipur Rules | Ride | IRDAI-licensed insurer | Reconcile ₹1L/₹3L (state) vs ₹5L health / ₹10L term life (central) + ₹5L passenger trip cover | YES (Ride) | `PENDING` | Founder / Broker | Annual |
| REG-05 | GST Section 9(5) & TCS | CGST Act s.9(5), s.52; Notif. 09/2026-CT(R) | All | GST Dept | 5% deemed-supplier GST (rides, food, unregistered delivery); 18% on platform fee if applicable; 0.5% TCS (retail) | YES | `PENDING` | CA | Monthly GSTR-1/3B/8 |
| REG-06 | FSSAI Aggregator | FSSAI Act & E-commerce Regs 2020 | Food | FSSAI (FoSCoS) | Central License (₹7,500/yr), merchant FSSAI verification & display, Form D-1 | YES (Food) | `NOT STARTED` | Legal / Ops | 1–5 yrs |
| REG-07 | Food Merchant Hygiene | FSSAI Act | Food | State Food Safety | Valid Basic/State/Central FSSAI per outlet before listing | YES (Food) | `NOT STARTED` | Merchant Ops | Per licence expiry |
| REG-08 | Consumer Protection | Consumer Protection Act 2019 & E-Commerce Rules | All | CCPA / Internal | Grievance Officer details, cancellation/refund policy, transparent fares, SLA tracking | YES | `PENDING` | Legal / Ops | Semi-annual |
| REG-09 | Data Privacy | DPDP Act 2023 & DPDP Rules 2025 | All | DPBI | Full compliance by **13 May 2027**: multilingual notices, consent logs, erasure/access, breach process, age gating | YES (by May 2027) | `PENDING` | Tech Lead / Legal | Continuous |
| REG-10 | Payments / PA | RBI Master Directions on Payment Aggregators | All | RBI / Authorized PA | No unregulated pooling; authorized PA + split KYB/PAN or CA-cleared flow; server webhook checks | YES | `PENDING` | Finance / Tech | Annual |
| REG-11 | SMS / DLT | TRAI TCCCPR 2018 | All | Telecom DLT Portal | PE registration, 6-char Header, approved OTP/booking/SOS SMS templates | YES | `PENDING` | Tech Lead | Annual |
| REG-12 | Cybersecurity | CERT-In Directions (2022) | All | CERT-In | NTP clock sync, **180-day log retention in India**, **6-hour reportable incident** workflow | YES | `PENDING` | DevOps / Sec | Annual |
| REG-13 | Parcel & Goods | MV Act goods permits; Contract Act | Parcel | Legal / Insurer | Prohibited goods list, liability cap, OTP handover, optional parcel insurance | YES (Parcel) | `NOT STARTED` | Legal / Ops | Annual |
| REG-14 | Partner Contracts & Labour | Indian Contract Act; Code on Social Security | All | Labour / Legal | Independent partner terms, payout terms, training log, no employee-like fixed shift mandates | YES | `PENDING` | Legal | Annual |
| REG-15 | Map / Data Licensing | OSM ODbL; Paid Provider ToS | All | Legal / Tech | Attribution compliance; verify offline tile-caching permissions before bundling | YES | `PENDING` | Tech Lead | Per contract |
