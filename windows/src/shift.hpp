#pragma once
#include <algorithm>
#include <cmath>
#include <string>
#include <vector>
#include "engine.hpp"

namespace paws {

enum ShiftStyle {
    ShiftRandom = 0,
    ShiftBicker = 1,
    ShiftFriendly = 2,
    ShiftNudge = 3
};

enum ShiftScenario {
    ScenarioBicker = 0,
    ScenarioFriendly = 1,
    ScenarioNudge = 2
};

enum ShiftComicMark {
    MarkNone = 0,
    MarkAnger = 1,
    MarkHeart = 2,
    MarkExclaim = 3,
    MarkSpark = 4,
    MarkSweat = 5
};

struct ShiftVisual {
    std::wstring bubbleText;
    unsigned bubbleTint = 0x35242b;
    double bubbleAlpha = 0;
    ShiftComicMark mark = MarkNone;
    double markAlpha = 0;
    double markPulse = 0;
    double markSide = 1;
};

struct ShiftActorFrame {
    int pet = 0;
    Pt pos{};
    Pose pose{};
    int huntCell = -1;
    double huntSide = 1;
    double alpha = 1;
    double factor = 1;
    ShiftVisual visual;
};

struct ShiftFrame {
    ShiftActorFrame outgoing;
    ShiftActorFrame incoming;
    bool finished = false;
};

struct ShiftVoiceCue {
    double time = 0;
    bool isIncoming = true;
    bool fired = false;
};

struct ShiftSession {
    bool active = false;
    int outgoingPet = 0;
    int incomingPet = 1;
    ShiftScenario scenario = ScenarioBicker;
    double startTime = 0;
    double duration = 5.0;
    Pt deskSpot{};
    double finalSide = 1;
    double zoom = .53;

    bool enterFromLeft = true;
    Pt meetCenter{};
    double outMeetX = 0, inMeetX = 0, enterStartX = 0, exitEndX = 0;
    std::wstring outLine1, outLine2, inLine1, inLine2, inTakeoverLine;
    std::vector<ShiftVoiceCue> cues;

    static double smooth(double x) {
        double u = limit(x, 0, 1);
        return u * u * (3 - 2 * u);
    }
    static double pulse4(double t, double start, double rise, double hold, double fall) {
        return smooth((t - start) / rise) * (1 - smooth((t - (start + rise + hold)) / fall));
    }

    static ShiftScenario resolveScenario(int style, int prevScenario, unsigned& rng) {
        if (style == ShiftBicker) return ScenarioBicker;
        if (style == ShiftFriendly) return ScenarioFriendly;
        if (style == ShiftNudge) return ScenarioNudge;
        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5;
        int cands[3]; int n = 0;
        for (int s = 0; s < 3; ++s) if (s != prevScenario) cands[n++] = s;
        return ShiftScenario(cands[rng % unsigned(n)]);
    }

    void begin(int outPet, int inPet, ShiftScenario scen, Pt spot, Box screenRect,
               double sideDir, double z, double t, unsigned& rng) {
        auto pick = [&](const wchar_t* const arr[], int count) -> std::wstring {
            rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5;
            return arr[rng % unsigned(count)];
        };

        active = true;
        outgoingPet = outPet;
        incomingPet = inPet;
        scenario = scen;
        startTime = t;
        deskSpot = spot;
        finalSide = sideDir;
        zoom = z;

        double leftSpace = spot.x - screenRect.l;
        double rightSpace = screenRect.r - spot.x;
        enterFromLeft = (leftSpace >= 175 * z || leftSpace >= rightSpace);
        double dir = enterFromLeft ? 1.0 : -1.0;

        double avgScale = z * (ratio[outPet] + ratio[inPet]) * 0.5;
        double faceGap = max(48.0, 76.0 * avgScale);
        double travelDist = max(135.0, 210.0 * z);

        double minX = screenRect.l + max(100.0, 130.0 * z);
        double maxX = screenRect.r - max(100.0, 130.0 * z);
        double minY = screenRect.t + max(110.0, 130.0 * z);
        double maxY = screenRect.b - max(52.0, 62.0 * z);
        meetCenter = {limit(spot.x, minX, maxX), limit(spot.y, minY, maxY)};

        inMeetX = meetCenter.x - dir * (faceGap * 0.52);
        outMeetX = meetCenter.x + dir * (faceGap * 0.48);
        enterStartX = inMeetX - dir * travelDist;
        exitEndX = outMeetX + dir * travelDist;

        const wchar_t* pronoun = (inPet == 0) ? L"本汪" : L"本喵";
        cues.clear();

        if (scen == ScenarioBicker) {
            duration = 5.35;
            static const wchar_t* const inOpen[] = {L"到点了！该我上工！", L"下班！把工位让出来！", L"换班啦，快挪窝！"};
            static const wchar_t* const outRep[] = {L"我就摸一下鱼！", L"急啥，还没摸够呢！", L"好好好，凶什么凶！"};
            static const wchar_t* const outEx[]  = {L"这破班就上到这！", L"行吧，下班溜了！", L"让给你，拜拜！"};
            static const wchar_t* const inEnd[]  = {L"接班！", L"工位归我啦~", L"正式上岗！"};
            inLine1 = pick(inOpen, 3);
            outLine1 = pick(outRep, 3);
            inLine2 = L"快走快走！";
            outLine2 = pick(outEx, 3);
            std::wstring endStr = pick(inEnd, 3);
            inTakeoverLine = (endStr == L"接班！") ? (std::wstring(pronoun) + endStr) : endStr;
            cues = {{1.25, true, false}, {1.95, false, false}, {2.65, true, false}, {4.82, true, false}};
        } else if (scen == ScenarioFriendly) {
            duration = 4.65;
            static const wchar_t* const inOpen[] = {L"辛苦啦，我来接班~", L"前辈休息，交给我！", L"来替你上工咯~"};
            static const wchar_t* const outRep[] = {L"主人就拜托你啦！", L"摸鱼开心，拜拜~", L"太好啦，下班咯！"};
            static const wchar_t* const outEx[]  = {L"拜拜，我去玩啦~", L"先溜去吃零食~", L"明天见！"};
            static const wchar_t* const inEnd[]  = {L"开工开工！", L"在线陪工~", L"随时待命！"};
            inLine1 = pick(inOpen, 3);
            outLine1 = pick(outRep, 3);
            inLine2 = L"包在我身上！";
            outLine2 = pick(outEx, 3);
            std::wstring endStr = pick(inEnd, 3);
            inTakeoverLine = (endStr == L"在线陪工~") ? (std::wstring(pronoun) + endStr) : endStr;
            cues = {{1.18, true, false}, {1.92, false, false}, {4.18, true, false}};
        } else {
            duration = 4.65;
            static const wchar_t* const inOpen[] = {L"醒醒！换班啦！", L"别睡啦，下班打卡！", L"戳戳，该交班咯！"};
            static const wchar_t* const outRep[] = {L"啊？已经下班了？！", L"呼啊…这就让位！", L"吓我一跳！"};
            static const wchar_t* const outEx[]  = {L"去补觉咯~", L"回家躺平啦~", L"困死，先撤！"};
            static const wchar_t* const inEnd[]  = {L"精神满满上岗！", L"值班中~", L"换我守着主人！"};
            inLine1 = pick(inOpen, 3);
            outLine1 = pick(outRep, 3);
            inLine2 = L"快去睡大觉吧~";
            outLine2 = pick(outEx, 3);
            std::wstring endStr = pick(inEnd, 3);
            inTakeoverLine = (endStr == L"值班中~") ? (std::wstring(pronoun) + endStr) : endStr;
            cues = {{1.22, true, false}, {1.88, false, false}, {4.18, true, false}};
        }
    }

    std::vector<int> consumeVoiceCues(double clock) {
        std::vector<int> due;
        if (!active) return due;
        double t = max(0.0, clock - startTime);
        for (auto& c : cues) {
            if (!c.fired && t >= c.time) {
                c.fired = true;
                due.push_back(c.isIncoming ? incomingPet : outgoingPet);
            }
        }
        return due;
    }

    ShiftFrame sample(double clock) const {
        double t = max(0.0, clock - startTime);
        double dir = enterFromLeft ? 1.0 : -1.0;

        ShiftFrame f{};
        f.outgoing.pet = outgoingPet;
        f.outgoing.factor = zoom * ratio[outgoingPet];
        f.outgoing.pose[Time] = fmod(clock, 200 * PI);

        f.incoming.pet = incomingPet;
        f.incoming.factor = zoom * ratio[incomingPet];
        f.incoming.pose[Time] = fmod(clock + 0.37, 200 * PI);

        auto& outF = f.outgoing;
        auto& inF = f.incoming;

        if (scenario == ScenarioBicker) {
            constexpr double arriveEnd = 1.08, clashEnd = 3.28, exitEnd = 4.42;
            if (t < arriveEnd) {
                double u = smooth(t / arriveEnd);
                inF.pos = {mix(enterStartX, inMeetX, u), meetCenter.y};
                inF.alpha = smooth(t / 0.28);
                inF.pose[Walk] = u < 0.92 ? 0.88 : mix(0.88, 0.2, (u - 0.92) / 0.08);
                inF.pose[Run] = u < 0.72 ? 0.35 : 0;
                inF.pose[Stride] = fmod(t * (incomingPet == 0 ? 10.6 : 12.2), 2 * PI);
                inF.pose[Yaw] = dir * 1.46;

                double notice = smooth((t - 0.50) / 0.48);
                outF.pos = {mix(deskSpot.x, outMeetX, notice), mix(deskSpot.y, meetCenter.y, notice)};
                outF.pose[Yaw] = mix(finalSide * 0.75, -dir * 1.38, notice);
                outF.pose[Watch] = -dir * 0.58 * notice;
                outF.pose[Walk] = (notice > 0.12 && notice < 0.88) ? 0.42 * sin(notice * PI) : 0;
                outF.pose[Stride] = fmod(t * 9.5, 2 * PI);
            } else if (t < clashEnd) {
                double ct = t - arriveEnd;
                double lean = smooth(ct / 0.22) * (1 - smooth((ct - 1.92) / 0.25));
                double closeOffset = 10.0 * zoom * lean;
                double tremor = sin(ct * 26.0) * 1.6 * zoom * lean;
                inF.pos = {inMeetX + dir * closeOffset + tremor, meetCenter.y};
                outF.pos = {outMeetX - dir * closeOffset - tremor, meetCenter.y};

                if (ct < 0.78) {
                    inF.pose[Yaw] = dir * 1.48;
                    if (ct > 0.12 && ct < 0.62) { inF.huntCell = 6; inF.huntSide = dir; inF.pos.x += dir * 4.0 * zoom; }
                    else inF.pose[Duck] = 0.75;
                    outF.pose[Yaw] = -dir * 1.48;
                    outF.pose[Duck] = 0.75;
                } else if (ct < 1.52) {
                    inF.pose[Yaw] = dir * 1.48; inF.pose[Duck] = 0.75;
                    outF.pose[Yaw] = -dir * 1.48;
                    if (ct > 0.84 && ct < 1.38) { outF.huntCell = 6; outF.huntSide = -dir; outF.pos.x -= dir * 4.0 * zoom; }
                    else outF.pose[Duck] = 0.75;
                } else {
                    double swatT = ct - 1.52;
                    inF.pose[Yaw] = dir * 1.48;
                    inF.huntCell = swatT < 0.18 ? 2 : (swatT < 0.48 ? 9 : 0);
                    if (swatT >= 0.18 && swatT < 0.48) inF.pos.x += dir * 8.0 * zoom;
                    inF.huntSide = dir;

                    double recoil = smooth((swatT - 0.16) / 0.14);
                    outF.pos.x = outMeetX + dir * (16.0 * zoom * recoil);
                    outF.pos.y = meetCenter.y - 7.0 * zoom * sin(limit((swatT - 0.16) / 0.30, 0, 1) * PI);
                    outF.pose[Yaw] = -dir * 1.48;
                    outF.huntCell = (swatT > 0.16 && swatT < 0.46) ? 8 : 0;
                    outF.huntSide = -dir;
                }

                double inB1 = pulse4(ct, 0.06, 0.14, 0.62, 0.14);
                double inB2 = pulse4(ct, 1.46, 0.12, 0.56, 0.14);
                if (inB2 > inB1 && inB2 > 0.02) { inF.visual.bubbleText = inLine2; inF.visual.bubbleAlpha = inB2; inF.visual.bubbleTint = 0xb73b58; }
                else if (inB1 > 0.02) { inF.visual.bubbleText = inLine1; inF.visual.bubbleAlpha = inB1; inF.visual.bubbleTint = 0xb73b58; }

                double outB1 = pulse4(ct, 0.72, 0.14, 0.68, 0.14);
                if (outB1 > 0.02) { outF.visual.bubbleText = outLine1; outF.visual.bubbleAlpha = outB1; outF.visual.bubbleTint = 0x9c4a24; }

                if (ct > 1.66 && ct < 2.08) {
                    inF.visual.mark = MarkSpark; inF.visual.markAlpha = pulse4(ct, 1.66, 0.06, 0.22, 0.14); inF.visual.markSide = dir; inF.visual.markPulse = ct * 14;
                    outF.visual.mark = MarkExclaim; outF.visual.markAlpha = pulse4(ct, 1.68, 0.06, 0.28, 0.14); outF.visual.markSide = -dir; outF.visual.markPulse = ct * 12;
                } else {
                    inF.visual.mark = MarkAnger; inF.visual.markAlpha = pulse4(ct, 0.08, 0.16, 1.38, 0.18); inF.visual.markSide = -dir; inF.visual.markPulse = ct * 9;
                    outF.visual.mark = MarkAnger; outF.visual.markAlpha = pulse4(ct, 0.42, 0.16, 1.05, 0.18); outF.visual.markSide = dir; outF.visual.markPulse = ct * 9 + 1.5;
                }
            } else if (t < exitEnd) {
                double et = t - clashEnd;
                double u = smooth(et / (exitEnd - clashEnd));
                outF.pos = {mix(outMeetX + dir * 16.0 * zoom, exitEndX, u), meetCenter.y};
                outF.alpha = 1 - smooth((u - 0.68) / 0.32);
                outF.pose[Walk] = 0.92; outF.pose[Run] = 0.28;
                outF.pose[Stride] = fmod(et * (outgoingPet == 0 ? 11.2 : 12.6), 2 * PI);
                outF.pose[Yaw] = dir * 1.46;

                double exB = pulse4(et, 0.04, 0.14, 0.68, 0.22);
                if (exB > 0.02) { outF.visual.bubbleText = outLine2; outF.visual.bubbleAlpha = exB; outF.visual.bubbleTint = 0x5c4751; }
                outF.visual.mark = MarkSweat; outF.visual.markAlpha = exB * 0.9; outF.visual.markSide = -dir; outF.visual.markPulse = et * 8;

                inF.pos = {inMeetX, meetCenter.y};
                inF.pose[Yaw] = dir * 1.22;
                inF.pose[Watch] = dir * 0.52;
            } else {
                double st = t - exitEnd;
                double total = max(0.2, duration - exitEnd);
                double walkDur = total * 0.56;
                double u = smooth(st / walkDur);
                outF.pos = {exitEndX, meetCenter.y}; outF.alpha = 0;
                inF.pos = {mix(inMeetX, deskSpot.x, u), mix(meetCenter.y, deskSpot.y, u)};
                if (st < walkDur) {
                    double trDir = deskSpot.x >= inMeetX ? 1.0 : -1.0;
                    inF.pose[Walk] = sin(u * PI) * 0.85;
                    inF.pose[Stride] = fmod(st * 11.0, 2 * PI);
                    inF.pose[Yaw] = mix(trDir * 1.4, finalSide * 0.85, u);
                } else {
                    double sitT = (st - walkDur) / max(0.05, total - walkDur);
                    inF.pose[Yaw] = finalSide * 0.85;
                    inF.pose[Tap] = pulse4(sitT, 0.08, 0.20, 0.36, 0.28);
                    inF.pose[Raised] = finalSide;
                }
                double tb = pulse4(st, walkDur * 0.65, 0.12, 0.45, 0.16);
                if (tb > 0.02) { inF.visual.bubbleText = inTakeoverLine; inF.visual.bubbleAlpha = tb; inF.visual.bubbleTint = 0x35242b; }
            }
        } else if (scenario == ScenarioFriendly) {
            constexpr double arriveEnd = 1.02, greetEnd = 2.68, exitEnd = 3.80;
            if (t < arriveEnd) {
                double u = smooth(t / arriveEnd);
                inF.pos = {mix(enterStartX, inMeetX, u), meetCenter.y};
                inF.alpha = smooth(t / 0.28);
                inF.pose[Walk] = u < 0.90 ? 0.85 : mix(0.85, 0.15, (u - 0.90) / 0.10);
                inF.pose[Stride] = fmod(t * (incomingPet == 0 ? 10.2 : 11.4), 2 * PI);
                inF.pose[Yaw] = dir * 1.44;

                double notice = smooth((t - 0.42) / 0.52);
                outF.pos = {mix(deskSpot.x, outMeetX, notice), mix(deskSpot.y, meetCenter.y, notice)};
                outF.pose[Yaw] = mix(finalSide * 0.78, -dir * 1.25, notice);
                outF.pose[Watch] = -dir * 0.52 * notice;
                outF.pose[Walk] = (notice > 0.12 && notice < 0.88) ? 0.38 * sin(notice * PI) : 0;
                outF.pose[Stride] = fmod(t * 9.0, 2 * PI);
            } else if (t < greetEnd) {
                double gt = t - arriveEnd;
                double nuzzle = pulse4(gt, 0.04, 0.24, 0.62, 0.24);
                double close = 12.0 * zoom * nuzzle;
                inF.pos = {inMeetX + dir * close, meetCenter.y};
                outF.pos = {outMeetX - dir * close, meetCenter.y};
                inF.pose[Yaw] = dir * 1.42; outF.pose[Yaw] = -dir * 1.42;

                if (gt < 0.92) {
                    inF.huntCell = 7; inF.huntSide = dir;
                    outF.huntCell = 7; outF.huntSide = -dir;
                } else {
                    int hc = gt < 1.08 ? 2 : 9;
                    inF.huntCell = hc; inF.huntSide = dir;
                    outF.huntCell = hc; outF.huntSide = -dir;
                }
                double inB = pulse4(gt, 0.06, 0.14, 0.66, 0.14);
                if (inB > 0.02) { inF.visual.bubbleText = inLine1; inF.visual.bubbleAlpha = inB; inF.visual.bubbleTint = 0x2f7d65; }
                double outB = pulse4(gt, 0.76, 0.14, 0.68, 0.16);
                if (outB > 0.02) { outF.visual.bubbleText = outLine1; outF.visual.bubbleAlpha = outB; outF.visual.bubbleTint = 0x2f7d65; }

                double ha = pulse4(gt, 0.18, 0.18, 1.05, 0.25);
                inF.visual.mark = MarkHeart; inF.visual.markAlpha = ha; inF.visual.markSide = dir; inF.visual.markPulse = gt * 7;
                outF.visual.mark = MarkHeart; outF.visual.markAlpha = ha * 0.95; outF.visual.markSide = -dir; outF.visual.markPulse = gt * 7 + 1.2;
            } else if (t < exitEnd) {
                double et = t - greetEnd;
                double u = smooth(et / (exitEnd - greetEnd));
                outF.pos = {mix(outMeetX, exitEndX, u), meetCenter.y};
                outF.alpha = 1 - smooth((u - 0.66) / 0.34);
                outF.pose[Walk] = 0.85; outF.pose[Stride] = fmod(et * 10.6, 2 * PI);
                outF.pose[Yaw] = dir * 1.44;
                double bye = pulse4(et, 0.04, 0.12, 0.62, 0.20);
                if (bye > 0.02) { outF.visual.bubbleText = outLine2; outF.visual.bubbleAlpha = bye; outF.visual.bubbleTint = 0x5c4751; }

                inF.pos = {inMeetX, meetCenter.y};
                inF.pose[Yaw] = dir * 1.38;
                inF.huntCell = et < 0.52 ? 9 : 8;
                inF.huntSide = dir;
            } else {
                double st = t - exitEnd;
                double total = max(0.2, duration - exitEnd);
                double walkDur = total * 0.56;
                double u = smooth(st / walkDur);
                outF.pos = {exitEndX, meetCenter.y}; outF.alpha = 0;
                inF.pos = {mix(inMeetX, deskSpot.x, u), mix(meetCenter.y, deskSpot.y, u)};
                if (st < walkDur) {
                    double trDir = deskSpot.x >= inMeetX ? 1.0 : -1.0;
                    inF.pose[Walk] = sin(u * PI) * 0.82;
                    inF.pose[Stride] = fmod(st * 10.8, 2 * PI);
                    inF.pose[Yaw] = mix(trDir * 1.38, finalSide * 0.85, u);
                } else {
                    double sitT = (st - walkDur) / max(0.05, total - walkDur);
                    inF.pose[Yaw] = finalSide * 0.85;
                    inF.pose[Tap] = pulse4(sitT, 0.08, 0.18, 0.36, 0.26);
                    inF.pose[Raised] = finalSide;
                }
                double tb = pulse4(st, walkDur * 0.60, 0.12, 0.44, 0.16);
                if (tb > 0.02) { inF.visual.bubbleText = inTakeoverLine; inF.visual.bubbleAlpha = tb; inF.visual.bubbleTint = 0x2f7d65; }
            }
        } else { // ScenarioNudge
            constexpr double arriveEnd = 1.00, wakeEnd = 2.68, exitEnd = 3.82;
            if (t < arriveEnd) {
                double u = smooth(t / arriveEnd);
                inF.pos = {mix(enterStartX, inMeetX, u), meetCenter.y};
                inF.alpha = smooth(t / 0.25);
                inF.pose[Walk] = 0.94; inF.pose[Run] = u < 0.78 ? 0.65 : 0.15;
                inF.pose[Stride] = fmod(t * (incomingPet == 0 ? 11.4 : 13.0), 2 * PI);
                inF.pose[Yaw] = dir * 1.46;

                double slide = smooth(t / 0.35);
                outF.pos = {mix(deskSpot.x, outMeetX, slide), mix(deskSpot.y, meetCenter.y, slide)};
                outF.pose[Nap] = 0.94;
                outF.pose[Yaw] = -dir * 1.15;
            } else if (t < wakeEnd) {
                double wt = t - arriveEnd;
                inF.pose[Yaw] = dir * 1.48; outF.pose[Yaw] = -dir * 1.42;
                if (wt < 0.62) {
                    inF.pos = {inMeetX + dir * 10.0 * zoom, meetCenter.y};
                    inF.huntCell = fmod(wt * 3.4, 1.0) < 0.5 ? 2 : 9;
                    inF.huntSide = dir;
                    if (wt < 0.38) {
                        outF.pos = {outMeetX, meetCenter.y};
                        outF.pose[Nap] = 0.92;
                    } else {
                        double hop = sin(limit((wt - 0.38) / 0.26, 0, 1) * PI);
                        outF.pos = {outMeetX, meetCenter.y - 16.0 * zoom * hop};
                        outF.huntCell = 8; outF.huntSide = -dir;
                    }
                } else {
                    inF.pos = {inMeetX, meetCenter.y};
                    inF.pose[Watch] = dir * 0.48;
                    if (wt > 1.18) { inF.huntCell = 9; inF.huntSide = dir; }
                    outF.pos = {outMeetX + dir * 6.0 * zoom, meetCenter.y};
                    outF.pose[Stretch] = wt < 1.32 ? 0.85 : 0.35;
                }
                double inB = pulse4(wt, 0.04, 0.12, 0.62, 0.14);
                if (inB > 0.02) { inF.visual.bubbleText = inLine1; inF.visual.bubbleAlpha = inB; inF.visual.bubbleTint = 0xcf721c; }
                double outB = pulse4(wt, 0.48, 0.12, 0.88, 0.16);
                if (outB > 0.02) { outF.visual.bubbleText = outLine1; outF.visual.bubbleAlpha = outB; outF.visual.bubbleTint = 0x35242b; }

                if (wt > 0.18 && wt < 0.56) {
                    inF.visual.mark = MarkSpark; inF.visual.markAlpha = pulse4(wt, 0.18, 0.06, 0.22, 0.10); inF.visual.markSide = dir; inF.visual.markPulse = wt * 14;
                }
                if (wt > 0.36 && wt < 0.96) {
                    outF.visual.mark = MarkExclaim; outF.visual.markAlpha = pulse4(wt, 0.36, 0.06, 0.38, 0.16); outF.visual.markSide = -dir; outF.visual.markPulse = wt * 12;
                }
            } else if (t < exitEnd) {
                double et = t - wakeEnd;
                double u = smooth(et / (exitEnd - wakeEnd));
                outF.pos = {mix(outMeetX + dir * 6.0 * zoom, exitEndX, u), meetCenter.y};
                outF.alpha = 1 - smooth((u - 0.66) / 0.34);
                outF.pose[Walk] = 0.78; outF.pose[Stride] = fmod(et * 9.2, 2 * PI);
                outF.pose[Yaw] = dir * 1.44;
                double bye = pulse4(et, 0.04, 0.12, 0.65, 0.20);
                if (bye > 0.02) { outF.visual.bubbleText = outLine2; outF.visual.bubbleAlpha = bye; outF.visual.bubbleTint = 0x5c4751; }

                inF.pos = {inMeetX, meetCenter.y};
                inF.pose[Yaw] = dir * 1.18;
                inF.pose[Watch] = dir * 0.45;
            } else {
                double st = t - exitEnd;
                double total = max(0.2, duration - exitEnd);
                double walkDur = total * 0.55;
                double u = smooth(st / walkDur);
                outF.pos = {exitEndX, meetCenter.y}; outF.alpha = 0;
                inF.pos = {mix(inMeetX, deskSpot.x, u), mix(meetCenter.y, deskSpot.y, u)};
                if (st < walkDur) {
                    double trDir = deskSpot.x >= inMeetX ? 1.0 : -1.0;
                    inF.pose[Walk] = sin(u * PI) * 0.86;
                    inF.pose[Stride] = fmod(st * 11.2, 2 * PI);
                    inF.pose[Yaw] = mix(trDir * 1.4, finalSide * 0.85, u);
                } else {
                    double sitT = (st - walkDur) / max(0.05, total - walkDur);
                    inF.pose[Yaw] = finalSide * 0.85;
                    inF.pose[Tap] = pulse4(sitT, 0.08, 0.18, 0.36, 0.26);
                    inF.pose[Raised] = finalSide;
                }
                double tb = pulse4(st, walkDur * 0.60, 0.12, 0.44, 0.16);
                if (tb > 0.02) { inF.visual.bubbleText = inTakeoverLine; inF.visual.bubbleAlpha = tb; inF.visual.bubbleTint = 0x2f7d65; }
            }
        }

        f.finished = (t >= duration);
        return f;
    }
};

} // namespace paws
