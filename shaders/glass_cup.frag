#version 460 core
#include <flutter/runtime_effect.glsl>

// Ray traces the 2.5D boba cup: tapered glass, volumetric 3-phase milk tea,
// caramelized glass-wall streaks, floating ice cubes, glossy tapioca pearls,
// a boba straw, and an animated 3D perforated boba ladle/scoop.
//
// World space matches PearlSim: metres, x right, y DOWN, z toward viewer,
// with the glass rim at y = 0.

precision highp float;

uniform vec4 uPlateRect;   // plate left, top, width, height in canvas pixels
uniform vec4 uCamera;      // cam y, cam z, sin(pitch), cos(pitch)
uniform vec4 uLens;        // tan(vfov/2), aspect, wall distance, pixel size
uniform vec4 uCup;         // rim radius, floor radius, inner depth, foot
uniform vec4 uTea;         // surface y, streak seed, AA samples, pearl count
uniform vec4 uMilk;        // top creamy milk rgb, streak reach (m)
uniform vec4 uSyrup;       // deep syrup / base rgb, streak strength
uniform vec4 uMid;         // mid-body / caramel-halo rgb, drink style (0, 1, 2)
uniform vec4 uBody;        // extinction rgb per metre, scattering density per metre
uniform vec4 uBlend;       // mix start, mix end, swirl amount, live swirlAngle
uniform vec4 uStrawA;      // bottom xyz, radius
uniform vec4 uStrawB;      // top xyz, 1 when visible
uniform vec4 uScoopPos;    // bowl center xyz, innerRadius
uniform vec4 uScoopU;      // handle axis U xyz, outerRadius
uniform vec4 uScoopV;      // mouth normal V xyz, 1 when visible
uniform vec4 uPourer;      // spoutX, spoutY, streamFlow (0..1), fillFrac (0..1)
uniform vec4 uPourerAxes;  // tiltAngle, pitcherVisible (0..1), iceCount (0..5), iceDrop (0..1)
uniform vec4 uStream;      // headU, tailU, impactX, splash
uniform vec4 uRipples[8];    // x, z, age, strength
uniform vec4 uPearls[36];    // x, y, z, radius
uniform vec4 uPearlMeta[36]; // kind, yaw, tilt, squash

uniform sampler2D uPlate;
uniform sampler2D uRoom;

out vec4 fragColor;

const float PI = 3.14159265;
const float WALL = 0.0032;
const float FAR = 1e5;
const float EPS = 2e-6;

// Media the ray can travel through.
const int OUTSIDE = 0;
const int GLASS = 1;
const int CAVITY = 2;
const int TEA = 3;

// Surfaces the ray can hit.
const int NONE = 0;
const int OUTER = 1;
const int FOOT = 2;
const int RIM = 3;
const int INNER = 4;
const int FLOOR = 5;
const int SURFACE = 6;
const int MOUTH = 7;
const int PEARL = 8;
const int STRAW = 9;
const int SCOOP = 10;
const int ICE = 11;
const int POURER = 12;
const int STREAM = 13;

// Golden-hour window key light: right, up (-y), and slightly behind the cup.
const vec3 SUN = vec3(0.842, -0.497, -0.209);

// --- noise -------------------------------------------------------------------

float hash1(vec3 p) {
  p = fract(p * vec3(0.1031, 0.1030, 0.0973));
  p += dot(p, p.yzx + 33.33);
  return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
  vec3 i = floor(p);
  vec3 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  float a = mix(hash1(i), hash1(i + vec3(1.0, 0.0, 0.0)), f.x);
  float b = mix(hash1(i + vec3(0.0, 1.0, 0.0)), hash1(i + vec3(1.0, 1.0, 0.0)), f.x);
  float c = mix(hash1(i + vec3(0.0, 0.0, 1.0)), hash1(i + vec3(1.0, 0.0, 1.0)), f.x);
  float d = mix(hash1(i + vec3(0.0, 1.0, 1.0)), hash1(i + vec3(1.0, 1.0, 1.0)), f.x);
  return mix(mix(a, b, f.y), mix(c, d, f.y), f.z);
}

float fbm(vec3 p) {
  return noise(p) * 0.55 + noise(p * 2.13 + 7.3) * 0.30 + noise(p * 4.37 + 1.7) * 0.15;
}

vec2 rot2(vec2 v, float a) {
  float c = cos(a);
  float s = sin(a);
  return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

// --- room & backdrop plate ---------------------------------------------------

vec3 room(vec3 d) {
  vec2 uv = vec2(0.5 + atan(d.x, -d.z) / (2.0 * PI),
                 0.5 + asin(clamp(d.y, -1.0, 1.0)) / PI);
  vec3 c = texture(uRoom, uv).rgb;
  return c * c * 16.0;
}

vec2 plateUv(vec3 p) {
  vec3 d = p - vec3(0.0, uCamera.x, uCamera.y);
  float depth = d.y * uCamera.z - d.z * uCamera.w;
  float up = -d.y * uCamera.w - d.z * uCamera.z;
  return vec2(0.5 + d.x / (depth * 2.0 * uLens.x * uLens.y),
              0.5 - up / (depth * 2.0 * uLens.x));
}

vec3 plate(vec2 uv) {
  return pow(texture(uPlate, clamp(uv, vec2(0.001), vec2(0.999))).rgb, vec3(2.2));
}

vec3 surroundings(vec3 ro, vec3 rd) {
  float counterY = uCup.z + uCup.w;
  float t = FAR;
  if (rd.y > 1e-4) t = (counterY - ro.y) / rd.y;
  if (rd.z < -1e-4) t = min(t, (-uLens.z - ro.z) / rd.z);
  vec3 far = room(rd);
  far = far / (1.0 + far * 0.45);
  if (t >= FAR || t < 0.0) return far;
  vec3 p = ro + rd * t;
  if (p.z > uCamera.y - 0.12) return far;
  vec2 uv = plateUv(p);
  vec2 edge = smoothstep(vec2(0.0), vec2(0.06), min(uv, 1.0 - uv));
  return mix(far, plate(uv), edge.x * edge.y);
}

// --- geometry ----------------------------------------------------------------

float innerRadius(float y) {
  return uCup.x + (uCup.y - uCup.x) * clamp(y / uCup.z, 0.0, 1.1);
}

float cone(vec3 ro, vec3 rd, float a, float k, float y0, float y1) {
  float w = a + k * ro.y;
  float A = rd.x * rd.x + rd.z * rd.z - k * k * rd.y * rd.y;
  float B = ro.x * rd.x + ro.z * rd.z - k * rd.y * w;
  float C = ro.x * ro.x + ro.z * ro.z - w * w;
  float disc = B * B - A * C;
  if (disc < 0.0 || abs(A) < 1e-9) return FAR;
  float s = sqrt(disc);
  float t0 = (-B - s) / A;
  float t1 = (-B + s) / A;
  float lo = min(t0, t1);
  float hi = max(t0, t1);
  float y = ro.y + rd.y * lo;
  if (lo > EPS && y >= y0 && y <= y1) return lo;
  y = ro.y + rd.y * hi;
  if (hi > EPS && y >= y0 && y <= y1) return hi;
  return FAR;
}

float disc(vec3 ro, vec3 rd, float y, float r0, float r1) {
  if (abs(rd.y) < 1e-6) return FAR;
  float t = (y - ro.y) / rd.y;
  if (t <= EPS) return FAR;
  vec2 p = ro.xz + rd.xz * t;
  float r = length(p);
  return (r >= r0 && r <= r1) ? t : FAR;
}

float pearlRadius(vec4 p) { return p.w; }

float straw(vec3 ro, vec3 rd, out float inside, out vec3 n) {
  inside = 0.0;
  n = vec3(0.0, -1.0, 0.0);
  if (uStrawB.w < 0.5) return FAR;
  vec3 axis = uStrawB.xyz - uStrawA.xyz;
  float len = length(axis);
  axis /= len;
  vec3 oc = ro - uStrawA.xyz;
  float da = dot(rd, axis);
  float oa = dot(oc, axis);
  vec3 d = rd - axis * da;
  vec3 o = oc - axis - axis * (oa - 1.0);
  o = oc - axis * oa;
  float A = dot(d, d);
  float B = dot(o, d);
  float C = dot(o, o) - uStrawA.w * uStrawA.w;
  float h = B * B - A * C;
  if (h < 0.0 || A < 1e-9) return FAR;
  h = sqrt(h);
  float t = (-B - h) / A;
  float along = oa + da * t;
  if (t > EPS && along > 0.0 && along < len) {
    n = (o + d * t) / uStrawA.w;
    return t;
  }
  t = (-B + h) / A;
  along = oa + da * t;
  if (t > EPS && along > 0.0 && along < len) {
    inside = 1.0;
    n = -(o + d * t) / uStrawA.w;
    return t;
  }
  return FAR;
}

// Perforated strainer holes at the bottom of the stainless-steel boba ladle.
bool inScoopHole(vec3 localDir) {
  if (localDir.y > -0.34) return false;
  vec2 q = localDir.xz;
  // Center hole + 6 surrounding drainage holes.
  if (length(q) < 0.125) return true;
  float ang = atan(q.y, q.x);
  float sector = round(ang / (PI / 3.0)) * (PI / 3.0);
  vec2 holeCenter = vec2(cos(sector), sin(sector)) * 0.48;
  return length(q - holeCenter) < 0.118;
}

// 3D perforated boba ladle: hemispherical steel bowl + neck + walnut handle.
// `kind` = 0 for brushed stainless steel, 1 for warm walnut wood handle.
float hitScoop(vec3 ro, vec3 rd, out vec3 n, out float kind) {
  n = vec3(0.0, -1.0, 0.0);
  kind = 0.0;
  if (uScoopV.w < 0.5) return FAR;

  vec3 C = uScoopPos.xyz;
  float rIn = uScoopPos.w;
  vec3 U = uScoopU.xyz;
  float rOut = uScoopU.w;
  vec3 V = uScoopV.xyz;
  vec3 W = normalize(cross(U, V));

  float bestT = FAR;
  float rimCap = 0.0018;

  // 1. Outer & inner spherical bowl shells
  vec3 oc = ro - C;
  float b = dot(oc, rd);
  for (int shell = 0; shell < 2; shell++) {
    float rad = shell == 0 ? rOut : rIn;
    float c = dot(oc, oc) - rad * rad;
    float disc = b * b - c;
    if (disc < 0.0) continue;
    float s = sqrt(disc);
    for (int root = 0; root < 2; root++) {
      float t = root == 0 ? (-b - s) : (-b + s);
      if (t <= EPS || t >= bestT) continue;
      vec3 hp = oc + rd * t;
      float lv = dot(hp, V);
      if (lv > rimCap) continue;
      vec3 ldir = vec3(dot(hp, U), lv, dot(hp, W)) / rad;
      if (inScoopHole(ldir)) continue;
      bestT = t;
      vec3 sn = hp / rad;
      n = shell == 0 ? sn : -sn;
      kind = 0.0;
    }
  }

  // 2. Bowl rim lip (thin flat ring at lv = rimCap)
  float dv = dot(rd, V);
  if (abs(dv) > 1e-6) {
    float t = (rimCap - dot(oc, V)) / dv;
    if (t > EPS && t < bestT) {
      vec3 hp = oc + rd * t;
      vec2 uw = vec2(dot(hp, U), dot(hp, W));
      float rr = length(uw);
      if (rr >= rIn && rr <= rOut) {
        bestT = t;
        n = dv < 0.0 ? V : -V;
        kind = 0.0;
      }
    }
  }

  // 3. Angled steel neck + walnut barista handle
  vec3 hStart = C + U * (rOut - 0.0015) - V * 0.0025;
  vec3 hAxis = normalize(U * 0.89 + V * 0.455);
  float hLen = 0.165;
  for (int seg = 0; seg < 2; seg++) {
    float a0 = seg == 0 ? 0.0 : 0.032;
    float a1 = seg == 0 ? 0.034 : hLen;
    float rad = seg == 0 ? 0.0038 : 0.0056;
    vec3 hoc = ro - hStart;
    float da = dot(rd, hAxis);
    float oa = dot(hoc, hAxis);
    vec3 d = rd - hAxis * da;
    vec3 o = hoc - hAxis * oa;
    float A = dot(d, d);
    float B = dot(o, d);
    float C2 = dot(o, o) - rad * rad;
    float h = B * B - A * C2;
    if (h >= 0.0 && A > 1e-9) {
      float t = (-B - sqrt(h)) / A;
      float along = oa + da * t;
      if (t > EPS && t < bestT && along >= a0 && along <= a1) {
        bestT = t;
        n = normalize(o + d * t);
        kind = float(seg);
      }
    }
    // End cap where wooden handle meets steel collar
    if (seg == 1 && abs(da) > 1e-6) {
      float t = (a0 - oa) / da;
      if (t > EPS && t < bestT) {
        vec3 q = hoc + rd * t - hAxis * a0;
        if (length(q) <= rad) {
          bestT = t;
          n = da < 0.0 ? -hAxis : hAxis;
          kind = 1.0;
        }
      }
    }
  }

  return bestT;
}

// Ray-capsule intersection helper for pitcher handle & pouring liquid stream.
float hitCapsule(vec3 ro, vec3 rd, vec3 a, vec3 b, float r, out vec3 n) {
  n = vec3(0.0, -1.0, 0.0);
  vec3 ba = b - a;
  vec3 oa = ro - a;
  float baba = dot(ba, ba);
  float bard = dot(ba, rd);
  float baoa = dot(ba, oa);
  float rdoa = dot(rd, oa);
  float oaoa = dot(oa, oa);
  float A = baba - bard * bard;
  float B = baba * rdoa - baoa * bard;
  float C = baba * oaoa - baoa * baoa - r * r * baba;
  float h = B * B - A * C;
  if (h >= 0.0 && abs(A) > 1e-9) {
    float t = (-B - sqrt(h)) / A;
    float y = baoa + t * bard;
    if (t > EPS && y > 0.0 && y < baba) {
      vec3 hp = ro + rd * t;
      n = normalize((hp - a) - ba * (y / baba));
      return t;
    }
    vec3 oc = (y <= 0.0) ? oa : (ro - b);
    float b2 = dot(rd, oc);
    float c2 = dot(oc, oc) - r * r;
    float h2 = b2 * b2 - c2;
    if (h2 > 0.0) {
      float tc = -b2 - sqrt(h2);
      if (tc > EPS) {
        n = normalize(oc + rd * tc);
        return tc;
      }
    }
  }
  return FAR;
}

// 3D sculpted brushed stainless-steel barista pitcher with pinched V-spout,
// rolled rim lip, curved ribbon handle, and visible liquid inside.
// `matKind`: 0 = outer brushed steel, 1 = inner cavity steel, 2 = milk tea inside pitcher.
float hitPourer(vec3 ro, vec3 rd, out vec3 n, out float matKind) {
  n = vec3(0.0, -1.0, 0.0);
  matKind = 0.0;
  if (uPourerAxes.y < 0.5) return FAR;

  float tilt = uPourerAxes.x;
  vec3 pivot = vec3(uPourer.x, uPourer.y, 0.0);
  vec3 lp = ro - pivot;
  vec3 ld = rd;
  lp.xy = rot2(lp.xy, tilt);
  ld.xy = rot2(ld.xy, tilt);
  // Shift so pitcher cylinder axis is at x = 0, rim at y = 0, base at y = 0.088
  // Spout tip sits right at lp.x = -0.033 (so pivot is at the spout lip!)
  lp.x -= 0.032;

  float best = FAR;
  vec3 bestN = vec3(0.0, -1.0, 0.0);
  float bestMat = 0.0;

  // Tapered barista pitcher body: top r = 0.026, bottom r = 0.037, height = 0.088
  float rTop = 0.026;
  float rBot = 0.037;
  float hPitch = 0.088;
  float kp = (rBot - rTop) / hPitch;

  float d = cone(lp, ld, rTop, kp, 0.001, hPitch);
  if (d < best) {
    best = d;
    vec3 hp = lp + ld * d;
    vec2 rad = normalize(hp.xz);
    // Subtle rolled flare near top rim & soft bevel near base
    float flare = smoothstep(0.012, 0.0, hp.y) * 0.28;
    float baseRnd = smoothstep(hPitch - 0.007, hPitch, hp.y) * 0.65;
    bestN = normalize(vec3(rad.x, -kp - flare + baseRnd, rad.y));
    // Brushed steel rim collar & base foot; borosilicate glass body showing the drink!
    bestMat = (hp.y < 0.011 || hp.y > hPitch - 0.007) ? 0.0 : 3.0;
  }
  d = cone(lp, ld, rTop - 0.0020, kp, 0.001, hPitch - 0.003);
  if (d < best) {
    best = d;
    vec3 hp = lp + ld * d;
    vec2 rad = normalize(hp.xz);
    bestN = -normalize(vec3(rad.x, -kp, rad.y));
    bestMat = 1.0;
  }
  d = disc(lp, ld, hPitch, 0.0, rBot);
  if (d < best) {
    best = d;
    bestN = vec3(0.0, 1.0, 0.0);
    bestMat = 0.0;
  }
  // Rolled stainless rim lip
  d = disc(lp, ld, 0.001, rTop - 0.0022, rTop + 0.0010);
  if (d < best) {
    best = d;
    vec3 hp = lp + ld * d;
    vec2 rad = normalize(hp.xz);
    bestN = normalize(vec3(rad.x * 0.35, -1.0, rad.y * 0.35));
    bestMat = 0.0;
  }

  // Pinched latte-art V-spout beak extending smoothly to lp.x = -0.033
  vec3 spN;
  d = hitCapsule(lp, ld, vec3(-0.024, 0.004, -0.0045), vec3(-0.032, 0.001, 0.0), 0.0024, spN);
  if (d < best) { best = d; bestN = spN; bestMat = 0.0; }
  d = hitCapsule(lp, ld, vec3(-0.024, 0.004, 0.0045), vec3(-0.032, 0.001, 0.0), 0.0024, spN);
  if (d < best) { best = d; bestN = spN; bestMat = 0.0; }
  d = hitCapsule(lp, ld, vec3(-0.025, 0.011, 0.0), vec3(-0.032, 0.0015, 0.0), 0.0032, spN);
  if (d < best) { best = d; bestN = spN; bestMat = 0.0; }

  // Visible milk-tea liquid surface inside the tilted pitcher right up to the spout
  if (abs(rd.y) > 1e-5) {
    float liqWorldY = uPourer.y + 0.004 + (1.0 - uPourer.z) * 0.006;
    float tLiq = (liqWorldY - ro.y) / rd.y;
    if (tLiq > EPS && tLiq < best) {
      vec3 hp = lp + ld * tLiq;
      if (hp.y > 0.001 && hp.y < hPitch - 0.004) {
        float rAt = rTop + kp * hp.y - 0.0018;
        if (length(hp.xz) <= rAt) {
          best = tLiq;
          vec3 wN = vec3(0.0, -1.0, 0.0);
          wN.xy = rot2(wN.xy, tilt);
          bestN = wN;
          bestMat = 2.0;
        }
      }
    }
  }

  // Smoothly curved circular-arc barista C-handle on the right (+x) side
  vec3 hMin = vec3(0.024, 0.003, -0.004);
  vec3 hMax = vec3(0.059, 0.077,  0.004);
  vec3 safeLd = vec3(
    abs(ld.x) < 1e-7 ? 1e-7 : ld.x,
    abs(ld.y) < 1e-7 ? 1e-7 : ld.y,
    abs(ld.z) < 1e-7 ? 1e-7 : ld.z
  );
  vec3 ht0 = (hMin - lp) / safeLd;
  vec3 ht1 = (hMax - lp) / safeLd;
  vec3 htSmall = min(ht0, ht1);
  vec3 htBig   = max(ht0, ht1);
  float htNear = max(max(htSmall.x, htSmall.y), htSmall.z);
  float htFar  = min(min(htBig.x, htBig.y), htBig.z);
  if (htFar > max(htNear, EPS) && htNear < best) {
    const vec3 hCenter = vec3(0.022, 0.040, 0.0);
    const float hMajor = 0.0325;
    const float hMinor = 0.0033;
    float t = max(htNear, EPS);
    float tEnd = min(htFar, best);
    for (int i = 0; i < 32; i++) {
      vec3 hp = lp + ld * t;
      vec3 q = hp - hCenter;
      float dTorus = length(vec2(length(q.xy) - hMajor, q.z)) - hMinor;
      float rWall = rTop + kp * hp.y;
      float dClip = ((rWall - 0.0003) - length(hp.xz)) / 1.01;
      float dHandle = max(dTorus, dClip);
      if (dHandle < 1e-5) {
        best = t;
        vec2 dirXY = normalize(q.xy);
        bestN = normalize(q - vec3(dirXY * hMajor, 0.0));
        bestMat = 0.0;
        break;
      }
      t += dHandle;
      if (t >= tEnd) break;
    }
  }

  if (best < FAR) {
    bestN.xy = rot2(bestN.xy, -tilt);
    n = normalize(bestN);
    matKind = bestMat;
  }
  return best;
}

// Gravity-driven parabolic milk-tea stream with falling head & tail.
float hitStream(vec3 ro, vec3 rd, out vec3 n, out float alongU) {
  n = vec3(0.0, 0.0, 1.0);
  alongU = 0.0;
  float flow = uPourer.z;
  float headU = uStream.x;
  float tailU = uStream.y;
  if (flow < 0.02 || headU - tailU < 0.02) return FAR;

  vec3 p0 = vec3(uPourer.x + 0.001, uPourer.y + 0.002, 0.0);
  float endY = min(uTea.x + 0.005, uCup.z);
  if (endY <= p0.y + 0.006) return FAR;
  vec3 p1 = vec3(uStream.z, endY, 0.0);

  float best = FAR;
  float uA = tailU;
  vec3 prev = vec3(
    mix(p0.x, p1.x, 1.0 - pow(1.0 - uA, 1.55)),
    mix(p0.y, p1.y, uA * uA * 0.65 + uA * 0.35),
    0.0
  );
  const int SEGS = 6;
  for (int i = 1; i <= SEGS; i++) {
    float frac = float(i) / float(SEGS);
    float u = mix(tailU, headU, frac);
    vec3 cur = vec3(
      mix(p0.x, p1.x, 1.0 - pow(1.0 - u, 1.55)),
      mix(p0.y, p1.y, u * u * 0.65 + u * 0.35),
      0.0
    );
    // Stream narrows slightly as gravity accelerates it, with rounded tip/tail
    float tipTaper = smoothstep(tailU, min(tailU + 0.06, headU), u) *
                     (1.0 - 0.25 * smoothstep(max(headU - 0.06, tailU), headU, u));
    float ripple = 1.0 + 0.06 * sin(u * 32.0 - uPourer.w * 26.0);
    float rad = mix(0.0044, 0.0025, u) * sqrt(flow) * max(tipTaper, 0.45) * ripple;
    vec3 sn;
    float d = hitCapsule(ro, rd, prev, cur, rad, sn);
    if (d < best) {
      best = d;
      n = sn;
      alongU = u;
    }
    prev = cur;
  }
  return best;
}

// Exact rounded-box SDF & analytical gradient for true rounded jelly silhouettes.
float sdRoundBox(vec3 p, vec3 b, float r) {
  vec3 q = abs(p) - (b - vec3(r));
  return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

vec3 roundBoxGrad(vec3 p, vec3 b, float r) {
  vec3 q = abs(p) - (b - vec3(r));
  vec3 g;
  if (max(q.x, max(q.y, q.z)) > 0.0) {
    g = normalize(max(q, 0.0));
  } else {
    g = step(q.yzx, q.xyz) * step(q.zxy, q.xyz);
  }
  return sign(p) * normalize(g + vec3(1e-6));
}

// True ray-traced rounded-box entry hit (sphere-traced inside rotated AABB).
float hitRoundedJelly(
  vec3 ro,
  vec3 rd,
  vec3 center,
  vec3 bSize,
  float cornerR,
  vec2 yawTilt,
  out vec3 nEntry
) {
  nEntry = vec3(0.0, -1.0, 0.0);
  vec3 p = ro - center;
  vec3 d = rd;
  p.xz = rot2(p.xz, yawTilt.x);
  d.xz = rot2(d.xz, yawTilt.x);
  p.xy = rot2(p.xy, yawTilt.y);
  d.xy = rot2(d.xy, yawTilt.y);

  vec3 invD = 1.0 / (sign(d) * max(abs(d), vec3(1e-6)));
  vec3 t0 = (-bSize - p) * invD;
  vec3 t1 = (bSize - p) * invD;
  vec3 tmin = min(t0, t1);
  vec3 tmax = max(t0, t1);
  float tNear = max(max(tmin.x, tmin.y), tmin.z);
  float tFar = min(min(tmax.x, tmax.y), tmax.z);
  if (tNear >= tFar || tFar <= EPS) return FAR;

  float t = max(tNear, EPS);
  if (tNear <= EPS && sdRoundBox(p + d * t, bSize, cornerR) < -1e-4) {
    return FAR;
  }

  for (int k = 0; k < 10; k++) {
    float dist = sdRoundBox(p + d * t, bSize, cornerR);
    if (dist < 1.5e-5) {
      vec3 ln = roundBoxGrad(p + d * t, bSize, cornerR);
      ln.xy = rot2(ln.xy, -yawTilt.y);
      ln.xz = rot2(ln.xz, -yawTilt.x);
      nEntry = normalize(ln);
      return t;
    }
    t += dist;
    if (t > tFar) return FAR;
  }
  return FAR;
}

// Exact internal chord exit for a refracted ray travelling inside a rounded jelly.
float exitRoundedJelly(
  vec3 pEntry,
  vec3 rdIn,
  vec3 center,
  vec3 bSize,
  float cornerR,
  vec2 yawTilt,
  out vec3 nExit
) {
  vec3 p = pEntry - center;
  vec3 d = rdIn;
  p.xz = rot2(p.xz, yawTilt.x);
  d.xz = rot2(d.xz, yawTilt.x);
  p.xy = rot2(p.xy, yawTilt.y);
  d.xy = rot2(d.xy, yawTilt.y);

  vec3 invD = 1.0 / (sign(d) * max(abs(d), vec3(1e-6)));
  vec3 t0 = (-bSize - p) * invD;
  vec3 t1 = (bSize - p) * invD;
  vec3 tmax = max(t0, t1);
  float tFarIn = min(min(tmax.x, tmax.y), tmax.z);

  float tBack = max(tFarIn, 0.001);
  for (int k = 0; k < 8; k++) {
    float dist = sdRoundBox(p + d * tBack, bSize, cornerR);
    if (dist < 2e-5) break;
    tBack -= dist;
    if (tBack <= 0.0005) {
      tBack = 0.0005;
      break;
    }
  }
  float L = max(tBack, 0.0006);
  vec3 ln = roundBoxGrad(p + d * L, bSize, cornerR);
  ln.xy = rot2(ln.xy, -yawTilt.y);
  ln.xz = rot2(ln.xz, -yawTilt.x);
  nExit = normalize(ln);
  return L;
}

// Rounded ice cube intersection (oriented rounded box floating at teaTop).
float roundedBoxEntryExit(
  vec3 ro,
  vec3 rd,
  vec3 center,
  vec3 bSize,
  vec2 yawTilt,
  out float tExit,
  out vec3 nEntry
) {
  tExit = FAR;
  nEntry = vec3(0.0, -1.0, 0.0);

  vec3 p = ro - center;
  vec3 d = rd;
  // Yaw around Y
  p.xz = rot2(p.xz, yawTilt.x);
  d.xz = rot2(d.xz, yawTilt.x);
  // Gentle tilt around X/Z
  p.xy = rot2(p.xy, yawTilt.y);
  d.xy = rot2(d.xy, yawTilt.y);

  vec3 invD = 1.0 / (sign(d) * max(abs(d), vec3(1e-6)));
  vec3 t0 = (-bSize - p) * invD;
  vec3 t1 = (bSize - p) * invD;
  vec3 tmin = min(t0, t1);
  vec3 tmax = max(t0, t1);
  float tNear = max(max(tmin.x, tmin.y), tmin.z);
  float tFar = min(min(tmax.x, tmax.y), tmax.z);
  if (tNear >= tFar || tFar <= EPS || tNear <= EPS) return FAR;

  // Smooth chamfered/rounded ice normal by blending box SDF gradient at hit
  vec3 hp = p + d * tNear;
  vec3 inner = bSize * 0.62;
  vec3 q = abs(hp) - inner;
  vec3 ln = sign(hp) * normalize(max(q, vec3(1e-4)));
  // Undo rotations for normal
  ln.xy = rot2(ln.xy, -yawTilt.y);
  ln.xz = rot2(ln.xz, -yawTilt.x);
  nEntry = normalize(ln);
  tExit = tFar;
  return tNear;
}

float hitIceCubes(vec3 ro, vec3 rd, out float tExit, out vec3 nIce) {
  float teaTop = uTea.x;
  float swirl = uBlend.w * 0.35;
  float best = FAR;
  tExit = FAR;
  nIce = vec3(0.0, -1.0, 0.0);

  int iceCount = int(uPourerAxes.z + 0.5);
  if (iceCount <= 0 || uPourer.w < 0.14) return FAR;

  float drop = clamp(uPourerAxes.w, 0.0, 1.0);
  float dropOff = (1.0 - drop) * (1.0 - drop) * 0.044 - sin(drop * PI * 2.0) * (1.0 - drop) * 0.003;

  // Up to 5 sculpted rounded ice cubes bobbing near the surface, clear of straw.
  for (int i = 0; i < 5; i++) {
    if (i >= iceCount) break;
    vec2 baseXZ;
    vec3 halfSize;
    vec2 angles;
    if (i == 0) {
      baseXZ = vec2(-0.0175, 0.0120);
      halfSize = vec3(0.0098, 0.0076, 0.0092);
      angles = vec2(0.42 + swirl, 0.21);
    } else if (i == 1) {
      baseXZ = vec2(0.0115, 0.0165);
      halfSize = vec3(0.0090, 0.0072, 0.0088);
      angles = vec2(1.65 + swirl, -0.18);
    } else if (i == 2) {
      baseXZ = vec2(-0.0135, -0.0155);
      halfSize = vec3(0.0094, 0.0074, 0.0090);
      angles = vec2(-0.85 + swirl, 0.16);
    } else if (i == 3) {
      baseXZ = vec2(0.0020, -0.0040);
      halfSize = vec3(0.0086, 0.0070, 0.0084);
      angles = vec2(0.95 + swirl, -0.14);
    } else {
      baseXZ = vec2(-0.0030, 0.0210);
      halfSize = vec3(0.0084, 0.0068, 0.0082);
      angles = vec2(-1.40 + swirl, 0.19);
    }
    vec2 xz = rot2(baseXZ, swirl);
    // Subtle bob when ripples pass
    float bob = 0.0;
    for (int r = 0; r < 4; r++) {
      vec4 w = uRipples[r];
      if (w.w > 0.0) {
        float d = length(xz - w.xy);
        bob += sin((d - w.z * 0.085) * 240.0) * exp(-w.z * 4.0) * w.w * 0.0022;
      }
    }
    // Protrude ~2.4mm above teaTop while ~12.5mm sits submerged below teaTop
    vec3 center = vec3(xz.x, teaTop + halfSize.y - 0.0024 + bob - dropOff, xz.y);
    float ex;
    vec3 ni;
    float d = roundedBoxEntryExit(ro, rd, center, halfSize, angles, ex, ni);
    if (d < best) {
      best = d;
      tExit = ex;
      nIce = ni;
    }
  }
  return best;
}

// --- materials & volumetric milk tea -----------------------------------------

float fresnel(float cosI, float n1, float n2) {
  float f0 = (n1 - n2) / (n1 + n2);
  f0 *= f0;
  return f0 + (1.0 - f0) * pow(1.0 - clamp(cosI, 0.0, 1.0), 5.0);
}

float windowGlow(vec3 d) {
  float a = atan(d.x, d.z);
  float panes = smoothstep(1.16, 1.22, a) * (1.0 - smoothstep(1.62, 1.72, a));
  panes *= 1.0 - 0.75 * (1.0 - smoothstep(0.012, 0.035, abs(a - 1.49)));
  float far = smoothstep(-1.86, -1.78, a) * (1.0 - smoothstep(-1.66, -1.60, a));
  return panes + far * 0.45;
}

// Rich caramelized tiger-stripes / taro smears / condensed-milk / strawberry
// compote / matcha cascades on the inside of the glass wall.
// Returns vec2(haloAmount, darkCoreAmount).
vec2 wallStreaks(vec3 p) {
  // Anchor height to the fixed full-cup span so rising milk tea never rubber-stretches!
  const float FULL_SPAN = 0.118;
  float fullTop = uCup.z - FULL_SPAN;
  float h = clamp((p.y - fullTop) / FULL_SPAN, -0.08, 1.0);
  if (p.y < uTea.x - 0.002 || h < -0.03 || uSyrup.w <= 0.01) return vec2(0.0);

  float seed = uTea.y;
  float style = uMid.w;
  // Rotate glass-wall coat with live 3D cup spin (`uBlend.w`)!
  vec2 dir = rot2(normalize(p.xz), uBlend.w);

  if (style < 0.5) {
    // 0: DIRTY BROWN SUGAR — horizontal-diagonal caramelized tiger-stripe bands
    float warp = fbm(vec3(dir * 3.0 + seed * 0.13, h * 3.4 + seed * 0.07)) - 0.5;
    float wave = 0.5 + 0.5 * sin(h * 25.0 + warp * 6.2 + noise(vec3(dir * 4.2, seed * 0.2)) * 3.5);
    float drips = fbm(vec3(dir * 6.4 + warp * 0.85, h * 2.6 + seed * 0.31));
    float cols = smoothstep(0.24, 0.68, drips);

    float topFade = smoothstep(0.03, 0.22 + 0.20 * noise(vec3(dir * 3.5, seed)), h);
    float tiger = (wave * 0.58 + drips * 0.48) * cols * topFade;
    tiger += smoothstep(0.62, 0.96, h) * drips * 0.28;

    float halo = smoothstep(0.30, 0.54, tiger) * uSyrup.w;
    float core = smoothstep(0.54, 0.76, tiger) * uSyrup.w;
    return vec2(clamp(halo, 0.0, 1.0), clamp(core, 0.0, 1.0));
  } else if (style < 1.5) {
    // 1: THAI MILK TEA — creamy condensed-milk ribbons swirling in the upper third
    float warp = fbm(vec3(dir * 3.4, h * 4.2 + seed * 0.09)) - 0.5;
    float cloud = fbm(vec3(dir * 4.8 + warp * 1.15, h * 3.6 + seed * 0.17));
    float topEnv = 1.0 - smoothstep(0.05, 0.44, h + warp * 0.20);
    float ribbon = smoothstep(0.36, 0.66, cloud) * topEnv * uSyrup.w;
    return vec2(ribbon, ribbon * 0.5);
  } else if (style < 2.5) {
    // 2: TARO MILK — velvety mashed taro-puree clouds smeared along lower 65%
    float warp = fbm(vec3(dir * 2.8, h * 3.2 + seed * 0.15)) - 0.5;
    float smear = fbm(vec3(dir * 4.4 + warp * 0.9, h * 3.8 + seed * 0.23));
    float lowEnv = smoothstep(0.14, 0.58, h + warp * 0.22);
    float v = smoothstep(0.34, 0.62, smear) * lowEnv * uSyrup.w;
    return vec2(v, v * 0.72);
  } else if (style < 3.5) {
    // 3: STRAWBERRY MILK — crushed ruby strawberry compote smears along lower 60%
    float warp = fbm(vec3(dir * 3.2, h * 3.8 + seed * 0.11)) - 0.5;
    float berry = fbm(vec3(dir * 5.4 + warp * 1.0, h * 4.6 + seed * 0.29));
    float chunks = noise(vec3(dir * 13.0, h * 11.0 + seed));
    float lowEnv = smoothstep(0.24, 0.72, h + warp * 0.20);
    float v = smoothstep(0.32, 0.62, berry + chunks * 0.18) * lowEnv * uSyrup.w;
    return vec2(v, v * smoothstep(0.42, 0.76, chunks + 0.25));
  } else if (style < 4.5) {
    // 4: MATCHA LATTE — wispy ceremonial green matcha cascades drifting down into oat milk
    float warp = fbm(vec3(dir * 3.0, h * 3.5 + seed * 0.17)) - 0.5;
    float wisp = fbm(vec3(dir * 4.6 + warp * 1.2, h * 3.0 + seed * 0.13));
    float midBand = (1.0 - smoothstep(0.34, 0.74, h + warp * 0.22)) * smoothstep(0.06, 0.28, h);
    float v = smoothstep(0.38, 0.68, wisp) * midBand * uSyrup.w;
    return vec2(v, v * 0.65);
  } else {
    // 5: CLASSIC MILK TEA — subtle roasted honey-caramel wisps along lower glass
    float warp = fbm(vec3(dir * 2.6, h * 3.0 + seed * 0.21)) - 0.5;
    float wisp = fbm(vec3(dir * 4.0 + warp * 0.8, h * 3.4 + seed * 0.07));
    float lowEnv = smoothstep(0.38, 0.88, h + warp * 0.18);
    float v = smoothstep(0.42, 0.70, wisp) * lowEnv * uSyrup.w;
    return vec2(v, v * 0.45);
  }
}

// Local 3-phase creamy milk-tea scattering albedo at any 3D point inside the cup.
vec3 sampleTeaAlbedo(vec3 p) {
  // Anchor gradient to fixed full-cup span so layers stay physically stable while pouring
  const float FULL_SPAN = 0.118;
  float fullTop = uCup.z - FULL_SPAN;
  float h = clamp((p.y - fullTop) / FULL_SPAN, 0.0, 1.0);
  float R = max(innerRadius(p.y), 0.01);
  float radial = clamp(length(p.xz) / R, 0.0, 1.0);

  // Swirl-advected coordinates so stirring visibly spirals the 3D marble!
  float twist = uBlend.w * (0.85 - 0.35 * h) + radial * uBlend.w * 0.45;
  vec2 qxz = rot2(p.xz, twist);

  float macro = fbm(vec3(qxz * 44.0, p.y * 24.0 + uTea.y * 0.13)) - 0.5;
  float detail = noise(vec3(qxz * 125.0 + macro * 1.6, p.y * 72.0)) - 0.5;
  float marble = (macro * 0.74 + detail * 0.26) * uBlend.z;

  float t = clamp((h + marble - uBlend.x) / max(uBlend.y - uBlend.x, 0.05), 0.0, 1.0);
  t = t * t * (3.0 - 2.0 * t);

  // 3-phase blend: creamy milk top -> rich mid-body/caramel -> deep base syrup
  vec3 c;
  if (t < 0.52) {
    c = mix(uMilk.rgb, uMid.rgb, t / 0.52);
  } else {
    c = mix(uMid.rgb, uSyrup.rgb, (t - 0.52) / 0.48);
  }

  // Couple nearby inner-wall streaks into the outer 5mm boundary layer of milk
  float wallProximity = smoothstep(0.76, 1.0, radial);
  if (wallProximity > 0.01) {
    vec2 ws = wallStreaks(p) * wallProximity;
    if (uMid.w > 0.5 && uMid.w < 1.5) {
      // Thai tea: wall ribbons are sweet ivory condensed milk!
      c = mix(c, vec3(0.95, 0.85, 0.69), ws.x * 0.78);
    } else if (uMid.w > 3.5 && uMid.w < 4.5) {
      // Matcha latte: wall wisps are rich ceremonial green matcha!
      c = mix(c, uMilk.rgb * 0.92, ws.x * 0.72);
    } else {
      c = mix(c, uMid.rgb * 0.95, ws.x * 0.62);
      c = mix(c, uSyrup.rgb * 0.85, ws.y * 0.72);
    }
  }

  return c;
}

// Energy-conserving 6-step volumetric ray-march through dense, creamy milk tea.
// Preserves 3D cylindrical dairy shading (never overexposes white milk) while
// keeping front-wall pearls crisp and deep pearls softly veiled in milk.
void marchTea(vec3 ro, vec3 rd, float dist, inout vec3 light, inout vec3 pass) {
  float maxMarch = min(dist, 0.056);
  const int STEPS = 6;
  float ds = maxMarch / float(STEPS);
  vec2 sunXZ = normalize(SUN.xz);

  for (int i = 0; i < STEPS; i++) {
    float s = (float(i) + 0.5) * ds;
    vec3 sp = ro + rd * s;
    float depth = max(sp.y - uTea.x, 0.0);
    float R = max(innerRadius(sp.y), 0.01);

    vec3 albedo = sampleTeaAlbedo(sp);

    // Directional subsurface illumination from the golden-hour window + top bounce:
    float sunProj = dot(sp.xz, sunXZ) / R; // -1 on shadow side, +1 on window side
    float sunRim = pow(clamp(sunProj * 0.5 + 0.5, 0.0, 1.0), 1.30);
    float topScatter = exp(-depth / 0.020);
    float floorShade = 1.0 - 0.14 * smoothstep(uCup.z - 0.024, uCup.z, sp.y);

    vec3 irrad = (vec3(0.54, 0.52, 0.50) +
                  vec3(0.42, 0.37, 0.30) * sunRim +
                  vec3(0.16, 0.15, 0.13) * topScatter) * floorShade;

    // Energy-conserving step transmittance so sum of (1 - stepTrans) <= 1.0
    float stepTrans = exp(-ds * uBody.w);
    vec3 colorKeep = exp(-ds * uBody.rgb * 0.16);

    light += pass * (1.0 - stepTrans) * albedo * irrad;
    pass *= stepTrans * colorKeep;
  }

  if (dist > maxMarch) {
    float rem = dist - maxMarch;
    pass *= exp(-rem * (uBody.w + uBody.rgb * 0.25));
  }
}

vec3 shadePearl(vec3 p, vec3 n, vec3 rd, int index, float inTea) {
  float tone = hash1(vec3(float(index) + 0.5, 3.1, 7.7));
  float open = 1.0;
  int count = int(uTea.w);
  for (int i = 0; i < 36; i++) {
    if (i >= count) break;
    if (i == index) continue;
    vec3 to = uPearls[i].xyz - p;
    float d2 = dot(to, to);
    float r = pearlRadius(uPearls[i]);
    if (d2 > r * r * 12.0) continue;
    float facing = dot(n, to) / sqrt(d2);
    open *= 1.0 - clamp(0.35 + facing * 0.65, 0.0, 1.0) * clamp(r * r / d2, 0.0, 1.0) * 0.82;
  }
  if (p.y > 0.0) {
    open *= 0.68 + 0.32 * clamp((uCup.z - p.y) / 0.012, 0.0, 1.0);
  }

  float ndl = dot(n, SUN);
  float ndv = clamp(-dot(n, rd), 0.0, 1.0);
  // Deep espresso tapioca core + warm brown-sugar cooked outer starch glow
  vec3 base = mix(vec3(0.024, 0.010, 0.0055), vec3(0.012, 0.0052, 0.0030), tone);
  vec3 c = base * (0.72 + 2.1 * clamp(ndl * 0.7 + 0.3, 0.0, 1.0) + 0.55 * clamp(-n.y, 0.0, 1.0));

  // Translucent amber-caramel rim glow of cooked tapioca skin
  float edge = pow(1.0 - ndv, 2.2);
  float backLit = clamp(dot(rd, SUN) * 0.5 + 0.5, 0.0, 1.0);
  c += vec3(0.21, 0.078, 0.020) * edge * (0.55 + 0.75 * clamp(ndl * 0.6 + 0.5, 0.0, 1.0) + 0.4 * backLit);
  c *= open;

  // Wet brown-sugar glaze reflection (super glossy when freshly scooped in air!)
  vec3 r = reflect(rd, n);
  float f = mix(0.055, 0.016, inTea) + mix(0.82, 0.26, inTea) * pow(1.0 - ndv, 4.6);
  c += min(room(r), vec3(15.0)) * f * mix(0.40, 1.0, open);

  float glint = pow(max(dot(r, normalize(SUN + vec3(-0.22, -0.25, 0.75))), 0.0), 84.0);
  float glint2 = pow(max(dot(r, normalize(vec3(-0.4, -0.7, 0.55))), 0.0), 42.0) * (1.0 - inTea);
  c += vec3(1.0, 0.94, 0.83) * (glint * mix(1.05, 0.62, inTea) + glint2 * 0.32) * open;
  return c;
}

// True dual-interface ray-traced refraction + Beer-Lambert volume transmission
// for Mango Popping Boba (1), Agar Boba (2), Lychee Jelly (3), Coconut Jelly (4).
void traceTranslucentTopping(
  vec3 pEntry,
  vec3 nEntry,
  vec3 rd,
  int index,
  vec4 q,
  vec4 qMeta,
  float inTea,
  inout vec3 light,
  inout vec3 pass,
  out vec3 nextRo,
  out vec3 nextRd
) {
  float kind = qMeta.x;
  float r = pearlRadius(q);
  float sq = clamp(qMeta.w, 0.72, 1.26);
  float invSqrtSq = inversesqrt(sq);
  float tone = hash1(vec3(float(index) + 0.5, 4.7, 9.1));

  // Strong neighbor crevice AO (just like Tapioca Boba) so stacked pieces pop!
  float open = 1.0;
  int count = int(uTea.w);
  for (int i = 0; i < 36; i++) {
    if (i >= count) break;
    if (i == index) continue;
    vec3 to = uPearls[i].xyz - pEntry;
    float d2 = dot(to, to);
    float rad = pearlRadius(uPearls[i]);
    if (d2 > rad * rad * 11.0) continue;
    float facing = dot(nEntry, to) / sqrt(d2);
    open *= 1.0 - clamp(0.32 + facing * 0.68, 0.0, 1.0) * clamp(rad * rad / d2, 0.0, 1.0) * 0.74;
  }
  if (pEntry.y > 0.0) {
    open *= 0.72 + 0.28 * clamp((uCup.z - pEntry.y) / 0.012, 0.0, 1.0);
  }

  float n1 = inTea > 0.5 ? 1.345 : 1.0;
  float n2 = kind < 1.5 ? 1.48 : (kind < 2.5 ? 1.46 : (kind < 3.5 ? 1.43 : 1.44));

  // 1. Entry interface Fresnel reflection & crisp wet specular highlight
  float cosI1 = max(-dot(rd, nEntry), 0.0);
  float F1 = fresnel(cosI1, n1, n2);
  vec3 r1 = reflect(rd, nEntry);
  vec3 frontSpec = min(room(r1), vec3(16.0)) * (F1 * mix(1.0, 1.8, inTea)) * mix(0.45, 1.0, open);
  float glint = pow(max(dot(r1, normalize(SUN + vec3(-0.20, -0.24, 0.72))), 0.0), 86.0);
  float glint2 = pow(max(dot(r1, normalize(vec3(-0.4, -0.7, 0.55))), 0.0), 44.0) * (1.0 - inTea);
  frontSpec += vec3(1.0, 0.96, 0.88) * (glint * mix(1.15, 0.68, inTea) + glint2 * 0.34 + windowGlow(r1) * 0.26 * (1.0 - inTea * 0.55)) * open;

  // 2. Snell's law refraction into the topping
  vec3 rdIn = refract(rd, nEntry, n1 / n2);
  if (dot(rdIn, rdIn) < 0.5) rdIn = rd;

  // 3. Exact internal path length L and exit surface normal nExit
  float L = r * 1.4;
  vec3 pExit = pEntry + rdIn * L;
  vec3 nExit = -nEntry;

  if (kind < 2.5) {
    vec3 scale = vec3(1.0 / invSqrtSq, 1.0 / sq, 1.0 / invSqrtSq);
    vec3 pStart = pEntry + rdIn * (EPS * 6.0);
    vec3 oc = (pStart - q.xyz) * scale;
    vec3 dir = rdIn * scale;
    float A = dot(dir, dir);
    float B = dot(oc, dir);
    float C = dot(oc, oc) - r * r;
    float h = max(B * B - A * C, 0.0);
    L = max((-B + sqrt(h)) / max(A, 1e-9), 0.0006);
    pExit = pStart + rdIn * L;
    nExit = normalize((pExit - q.xyz) * scale * scale);
  } else {
    vec3 halfSize = kind < 3.5
      ? vec3(r * 1.18 * invSqrtSq, r * 0.64 * sq, r * 0.90 * invSqrtSq)
      : vec3(r * 0.92 * invSqrtSq, r * 0.84 * sq, r * 0.92 * invSqrtSq);
    float minAxis = min(halfSize.x, min(halfSize.y, halfSize.z));
    float cornerR = kind < 3.5 ? minAxis * 0.42 : minAxis * 0.26;
    L = exitRoundedJelly(pEntry, rdIn, q.xyz, halfSize, cornerR, qMeta.yz, nExit);
    pExit = pEntry + rdIn * L;
  }

  // 4. Physical Beer-Lambert absorption & internal subsurface scatter
  vec3 sigmaAbsorb;
  float sigmaScatter;
  vec3 scatterAlbedo;
  vec3 caustic = vec3(0.0);

  float ndl = clamp(dot(nEntry, SUN) * 0.65 + 0.35, 0.0, 1.0);
  float exitLit = clamp(dot(nExit, SUN) * 0.6 + 0.4, 0.0, 1.0);
  float backLit = clamp(dot(rdIn, SUN) * 0.5 + 0.5, 0.0, 1.0);
  vec3 irrad = (vec3(0.46, 0.44, 0.42) + vec3(0.48, 0.42, 0.34) * ndl + vec3(0.28, 0.23, 0.18) * backLit) * open;

  if (kind < 1.5) {
    // 1: MANGO POPPING BOBA — clear golden-orange juice lens inside taut alginate skin
    sigmaAbsorb = mix(vec3(16.0, 88.0, 390.0), vec3(22.0, 112.0, 420.0), tone);
    sigmaScatter = 32.0;
    scatterAlbedo = vec3(1.00, 0.50, 0.03);
    // Focused internal caustic where sunlight refracts through the liquid sphere
    float focus = pow(max(dot(nExit, normalize(SUN + vec3(-0.1, 0.15, 0.2))), 0.0), 3.2);
    caustic = vec3(1.00, 0.64, 0.06) * (focus * 0.62 + 0.18 * exitLit) * exp(-L * 38.0) * open;
  } else if (kind < 2.5) {
    // 2: AGAR BOBA — glassy crystal-clear konjac pearl with subtle pearlescent glow
    sigmaAbsorb = vec3(18.0, 20.0, 24.0);
    sigmaScatter = 26.0;
    scatterAlbedo = mix(vec3(0.88, 0.87, 0.85), uMilk.rgb, 0.18 * inTea);
    float focus = pow(max(dot(nExit, SUN), 0.0), 4.0);
    caustic = vec3(0.95, 0.94, 0.91) * focus * 0.28 * exp(-L * 20.0) * open;
  } else if (kind < 3.5) {
    // 3: LYCHEE JELLY — watery translucent opalescent strip with delicate blush edge
    sigmaAbsorb = vec3(24.0, 32.0, 32.0);
    sigmaScatter = 52.0;
    scatterAlbedo = mix(vec3(0.96, 0.89, 0.90), vec3(0.92, 0.85, 0.87), tone);
    caustic = vec3(1.00, 0.92, 0.93) * pow(exitLit, 2.2) * 0.18 * exp(-L * 24.0) * open;
  } else {
    // 4: COCONUT JELLY (Nata de Coco) — chewy translucent milky-ivory fibrous cube
    float fiber = noise(pEntry * 310.0 + float(index) * 3.7);
    sigmaAbsorb = vec3(30.0, 34.0, 48.0);
    sigmaScatter = 108.0 + fiber * 28.0;
    scatterAlbedo = mix(vec3(0.93, 0.91, 0.85), vec3(0.98, 0.96, 0.90), fiber * 0.6 + tone * 0.4);
    caustic = vec3(0.99, 0.96, 0.88) * pow(exitLit, 2.4) * 0.14 * exp(-L * 34.0) * open;
  }

  vec3 trans = exp(-L * sigmaAbsorb);
  float scatterProb = 1.0 - exp(-L * sigmaScatter);
  vec3 volLight = scatterProb * scatterAlbedo * irrad + caustic;

  // 5. Exit interface Fresnel & refraction back into tea/air
  float cosI2 = max(dot(rdIn, nExit), 0.0);
  float F2 = fresnel(cosI2, n2, n1);
  vec3 r2 = reflect(rdIn, -nExit);
  vec3 backRefl = min(room(r2), vec3(11.0)) * (F2 * mix(1.0, 1.9, inTea)) * trans * mix(0.45, 0.95, open);

  vec3 rdOut = refract(rdIn, -nExit, n2 / n1);
  if (dot(rdOut, rdOut) < 0.5) {
    // Grazing internal reflection at exit: boost rim glint & keep ray moving
    backRefl += min(room(r2), vec3(8.0)) * 0.24 * trans * open;
    rdOut = normalize(mix(rdIn, r2, 0.28));
  }

  light += pass * (frontSpec + (1.0 - F1) * (volLight + backRefl));
  pass *= (1.0 - F1) * (1.0 - F2 * 0.65) * trans * (1.0 - scatterProb * 0.72);
  nextRo = pExit + rdOut * (EPS * 4.0);
  nextRd = rdOut;
}

vec3 shadeScoop(vec3 p, vec3 n, vec3 rd, float kind) {
  float ndv = clamp(-dot(n, rd), 0.0, 1.0);
  float ndl = clamp(dot(n, SUN) * 0.72 + 0.28, 0.0, 1.0);
  vec3 r = reflect(rd, n);

  if (kind > 0.5) {
    // Warm satin walnut wood barista handle
    float grain = fbm(p * vec3(160.0, 55.0, 160.0));
    vec3 wood = mix(vec3(0.095, 0.044, 0.020), vec3(0.185, 0.092, 0.042), grain);
    vec3 c = wood * (0.55 + 1.85 * ndl);
    float coatF = 0.035 + 0.35 * pow(1.0 - ndv, 5.0);
    c += min(room(r), vec3(10.0)) * coatF * 0.55;
    return c;
  }

  // Brushed stainless-steel boba strainer ladle
  vec3 env1 = min(room(r), vec3(14.0));
  vec3 env2 = min(room(normalize(r + vec3(0.12, -0.08, 0.09))), vec3(12.0));
  vec3 env = mix(env1, env2, 0.45);
  vec3 metalTint = vec3(0.84, 0.82, 0.79);
  float f = 0.56 + 0.42 * pow(1.0 - ndv, 4.5);
  vec3 c = env * metalTint * f * 0.72;
  c += metalTint * (0.12 + 0.28 * ndl);
  float spec = pow(max(dot(r, normalize(SUN + vec3(-0.15, -0.2, 0.6))), 0.0), 54.0);
  c += vec3(1.0, 0.95, 0.86) * (spec * 1.15 + windowGlow(r) * 0.35);
  return c;
}

vec3 shadeStraw(vec3 p, vec3 n, vec3 rd, float inside) {
  vec3 base = vec3(0.038, 0.020, 0.013);
  float ndl = clamp(dot(n, SUN) * 0.75 + 0.25, 0.0, 1.0);
  vec3 c = base * (0.72 + 2.35 * ndl);
  if (inside > 0.5) return c * 0.42;
  float ndv = clamp(-dot(n, rd), 0.0, 1.0);
  vec3 r = reflect(rd, n);
  c += vec3(0.66, 0.58, 0.49) * (0.035 + 0.48 * pow(1.0 - ndv, 5.0));
  c += vec3(1.0, 0.94, 0.85) * windowGlow(r) * 0.24;
  return c;
}

vec3 shadePourer(vec3 p, vec3 n, vec3 rd, float matKind) {
  if (matKind > 2.5) {
    // Borosilicate glass barista carafe body revealing the live milk tea inside!
    float ndv = clamp(-dot(n, rd), 0.0, 1.0);
    float ndl = clamp(dot(n, SUN) * 0.65 + 0.35, 0.0, 1.0);
    vec3 r = reflect(rd, n);
    float liqWorldY = uPourer.y + 0.006 + uPourer.w * 0.024;
    float sub = smoothstep(liqWorldY - 0.004, liqWorldY + 0.004, p.y);
    float swirl = fbm(vec3(p.x * 75.0, p.y * 55.0 + uTea.y * 0.13, p.z * 75.0));
    float grad = clamp((p.y - liqWorldY) / 0.068, 0.0, 1.0);
    vec3 drinkCol = mix(uMilk.rgb, mix(uMid.rgb, uSyrup.rgb, grad * 0.65), clamp(grad * 0.85 + swirl * 0.35 - 0.15, 0.0, 1.0));
    vec3 teaBody = drinkCol * (0.56 + 0.56 * ndl);
    // Clear glass upper headspace above liquid line
    vec3 glassAir = min(room(rd), vec3(8.0)) * 0.38 + vec3(0.18, 0.17, 0.16);
    vec3 interior = mix(glassAir, teaBody, sub);
    // Crisp borosilicate glass Fresnel & golden-hour window specular
    float f = 0.045 + 0.78 * pow(1.0 - ndv, 4.4);
    vec3 spec = min(room(r), vec3(15.0)) * f * 0.78;
    float glint = pow(max(dot(r, normalize(SUN + vec3(-0.18, -0.22, 0.68))), 0.0), 82.0);
    spec += vec3(1.0, 0.96, 0.88) * (glint * 0.95 + windowGlow(r) * 0.32);
    return interior * (1.0 - f * 0.45) + spec;
  }
  if (matKind > 1.5) {
    // Rich milk tea visible inside the tilted pitcher mouth
    float ndv = clamp(-dot(n, rd), 0.0, 1.0);
    float swirl = fbm(vec3(p.x * 95.0, p.y * 95.0, p.z * 95.0));
    vec3 r = reflect(rd, n);
    vec3 tea = mix(uMilk.rgb, uMid.rgb, 0.28 + 0.32 * swirl) * 0.92;
    tea += min(room(r), vec3(10.0)) * (0.04 + 0.35 * pow(1.0 - ndv, 4.0));
    return tea;
  }
  // Fine brushed-stainless horizontal grain for photorealistic barista pitcher metal
  float brush = noise(vec3(p.x * 60.0, p.y * 480.0, p.z * 60.0)) - 0.5;
  vec3 bn = normalize(n + vec3(0.0, brush * 0.06, 0.0));
  vec3 c = shadeScoop(p, bn, rd, 0.0);
  if (matKind > 0.5) {
    return c * 0.28 + mix(uMilk.rgb, uMid.rgb, 0.5) * 0.12;
  }
  return c;
}

vec3 shadeStream(vec3 p, vec3 n, vec3 rd, float alongU) {
  float ndv = clamp(-dot(n, rd), 0.0, 1.0);
  float ndl = clamp(dot(n, SUN) * 0.68 + 0.32, 0.0, 1.0);
  float flowRibbon = fbm(vec3(p.x * 110.0, p.y * 55.0 - uPourer.w * 24.0, p.z * 110.0));
  vec3 base = mix(uMilk.rgb, uMid.rgb, 0.26 + 0.34 * flowRibbon);
  vec3 c = base * (0.58 + 0.62 * ndl);
  // Wet glossy specular sheath + window reflection along the pouring liquid
  vec3 r = reflect(rd, n);
  float f = 0.04 + 0.65 * pow(1.0 - ndv, 4.2);
  c += min(room(r), vec3(14.0)) * f * 0.65;
  float glint = pow(max(dot(r, normalize(SUN + vec3(-0.18, -0.22, 0.68))), 0.0), 72.0);
  c += vec3(1.0, 0.96, 0.88) * (glint * 0.85 + windowGlow(r) * 0.24);
  return c;
}

float beads(vec3 p, inout vec3 n, float cell, float chance) {
  vec2 rp = rot2(p.xz, uBlend.w);
  float angle = atan(rp.x, rp.y);
  vec2 q = vec2(angle * 0.041, p.y) / cell;
  vec2 id = floor(q);
  float keep = hash1(vec3(id, cell * 9000.0));
  if (keep > chance) return 0.0;
  vec2 spot = 0.5 + 0.44 * (vec2(hash1(vec3(id, 11.0)), hash1(vec3(id, 23.0))) - 0.5);
  float size = 0.12 + 0.16 * hash1(vec3(id, 37.0));
  vec2 d = (q - id - spot) / size;
  d.y *= 0.88;
  float r = length(d);
  if (r > 1.0) return 0.0;
  vec3 side = normalize(vec3(p.z, 0.0, -p.x));
  n = normalize(n + (side * d.x + vec3(0.0, 1.0, 0.0) * d.y) * 0.85 * r);
  return 1.0 - smoothstep(0.82, 1.0, r);
}

vec3 teaNormal(vec3 p, out float foam) {
  vec2 slope = vec2(0.0);
  for (int i = 0; i < 8; i++) {
    vec4 w = uRipples[i];
    if (w.w <= 0.0) continue;
    vec2 to = p.xz - w.xy;
    float d = length(to) + 1e-5;
    float front = d - w.z * 0.085;
    float env = exp(-front * front / 0.000045) * exp(-w.z * 4.2);
    slope += to / d * sin(front * 1120.0) * env * w.w * 1.45;
  }

  // Gentle swirl dimple + surface wave when stirred
  float r = length(p.xz);
  float R = innerRadius(p.y);
  vec2 radial = p.xz / max(r, 1e-5);
  // Creamy meniscus climbing the glass wall
  slope -= radial * smoothstep(R - 0.0030, R, r) * 1.25;

  // Silky micro-foam bubble ring along the glass wall & subtle central crema
  foam = smoothstep(R * 0.82, R * 0.995, r) * 0.38;
  // Frothy splash crown right where the pouring stream plunges into the milk tea
  if (uStream.w > 0.08) {
    vec2 imp = p.xz - vec2(uStream.z, 0.0);
    float dImp = length(imp);
    float crown = exp(-pow((dImp - 0.0065) / 0.0055, 2.0)) * uStream.w;
    foam = max(foam, crown * 0.72);
    slope += (imp / max(dImp, 1e-4)) * sin(dImp * 680.0 - uPourer.w * 24.0) * exp(-dImp * 110.0) * uStream.w * 0.65;
  }
  float ring = smoothstep(R * 0.64, R * 0.99, r);
  vec2 sp = rot2(p.xz, uBlend.w * 0.5);
  float patches = smoothstep(0.44, 0.72, noise(vec3(sp * 95.0, uTea.y)));
  for (int k = 0; k < 2; k++) {
    float cell = k == 0 ? 0.0030 : 0.0018;
    vec2 q = sp / cell + float(k) * 4.7;
    vec2 id = floor(q);
    float chance = hash1(vec3(id, uTea.y + float(k)));
    if (chance > ring * patches * 0.95) continue;
    vec2 d = (q - id - 0.5) / (0.27 + 0.22 * hash1(vec3(id, 5.0)));
    float b = length(d);
    if (b < 1.0) {
      slope += d * 0.85 * b;
      foam = max(foam, 0.42 + 0.58 * smoothstep(0.50, 0.95, b));
    }
  }
  return normalize(vec3(slope.x, -1.0, slope.y));
}

// --- ray trace ---------------------------------------------------------------

vec4 trace(vec3 ro, vec3 rd) {
  float k = (uCup.y - uCup.x) / uCup.z;
  float bottom = uCup.z + uCup.w;
  float teaTop = uTea.x;
  int count = int(uTea.w);

  vec3 light = vec3(0.0);
  vec3 pass = vec3(1.0);
  int medium = OUTSIDE;
  bool touched = false;

  for (int step = 0; step < 16; step++) {
    float t = FAR;
    int hit = NONE;
    int which = -1;
    vec4 q = vec4(0.0);
    vec4 qMeta = vec4(0.0, 0.0, 0.0, 1.0);
    vec3 pearlN = vec3(0.0);
    float d;
    float bore = 0.0;
    vec3 strawN = vec3(0.0);
    vec3 scoopN = vec3(0.0);
    float scoopKind = 0.0;
    vec3 pourerN = vec3(0.0);
    float pourerIn = 0.0;
    vec3 streamN = vec3(0.0);
    float streamU = 0.0;
    float iceExit = FAR;
    vec3 iceN = vec3(0.0);

    if (medium == OUTSIDE || medium == GLASS) {
      d = cone(ro, rd, uCup.x + WALL, k, 0.0, bottom);
      if (d < t) { t = d; hit = OUTER; }
      d = disc(ro, rd, bottom, 0.0, innerRadius(bottom) + WALL);
      if (d < t) { t = d; hit = FOOT; }
      d = disc(ro, rd, 0.0, uCup.x, uCup.x + WALL);
      if (d < t) { t = d; hit = RIM; }
    }
    if (medium != OUTSIDE) {
      d = cone(ro, rd, uCup.x, k, 0.0, uCup.z);
      if (d < t) { t = d; hit = INNER; }
      d = disc(ro, rd, uCup.z, 0.0, uCup.y);
      if (d < t) { t = d; hit = FLOOR; }
    }
    if (medium == OUTSIDE || medium == CAVITY) {
      d = disc(ro, rd, 0.0, 0.0, uCup.x);
      if (d < t) { t = d; hit = MOUTH; }
      vec3 scN;
      float scK;
      d = hitScoop(ro, rd, scN, scK);
      if (d < t) { t = d; hit = SCOOP; scoopN = scN; scoopKind = scK; }
      vec3 prN;
      float prIn;
      d = hitPourer(ro, rd, prN, prIn);
      if (d < t) { t = d; hit = POURER; pourerN = prN; pourerIn = prIn; }
      vec3 stN;
      float stU;
      d = hitStream(ro, rd, stN, stU);
      if (d < t) { t = d; hit = STREAM; streamN = stN; streamU = stU; }
    }
    if (medium == CAVITY || medium == TEA) {
      if (uPourer.w > 0.005) {
        d = disc(ro, rd, teaTop, 0.0, innerRadius(teaTop));
        if (d < t) { t = d; hit = SURFACE; }
      }
      float iEx;
      vec3 iN;
      d = hitIceCubes(ro, rd, iEx, iN);
      if (d < t) { t = d; hit = ICE; iceExit = iEx; iceN = iN; }
    }
    if (medium != GLASS) {
      float s;
      vec3 sn;
      d = straw(ro, rd, s, sn);
      if (d < t) { t = d; hit = STRAW; bore = s; strawN = sn; }
      for (int i = 0; i < 36; i++) {
        if (i >= count) break;
        vec4 p = uPearls[i];
        if (medium == OUTSIDE && p.y > 0.012) continue;
        float r = pearlRadius(p);
        if (r <= 1e-5) continue;
        vec4 meta = uPearlMeta[i];
        float kind = meta.x;
        float sq = clamp(meta.w, 0.72, 1.26);
        float invSqrtSq = inversesqrt(sq);
        if (kind < 2.5) {
          // Volume-preserving squashed sphere (Tapioca, Mango Popping, Agar)
          vec3 scale = vec3(1.0 / invSqrtSq, 1.0 / sq, 1.0 / invSqrtSq);
          vec3 oc = (ro - p.xyz) * scale;
          vec3 dir = rd * scale;
          float A = dot(dir, dir);
          float B = dot(oc, dir);
          float h = B * B - A * (dot(oc, oc) - r * r);
          if (h < 0.0) continue;
          float s = sqrt(h);
          d = (-B - s) / A;
          if (d > EPS && d < t) {
            t = d;
            hit = PEARL;
            which = i;
            q = p;
            qMeta = meta;
            vec3 hp = ro + rd * d;
            pearlN = normalize((hp - p.xyz) * scale * scale);
          }
        } else {
          // True rounded-box SDF jelly strip (Lychee = 3) or beveled cube (Coconut = 4)
          vec3 halfSize = kind < 3.5
            ? vec3(r * 1.18 * invSqrtSq, r * 0.64 * sq, r * 0.90 * invSqrtSq)
            : vec3(r * 0.92 * invSqrtSq, r * 0.84 * sq, r * 0.92 * invSqrtSq);
          float minAxis = min(halfSize.x, min(halfSize.y, halfSize.z));
          float cornerR = kind < 3.5 ? minAxis * 0.42 : minAxis * 0.26;
          vec3 jN;
          d = hitRoundedJelly(ro, rd, p.xyz, halfSize, cornerR, meta.yz, jN);
          if (d > EPS && d < t) {
            t = d;
            hit = PEARL;
            which = i;
            q = p;
            qMeta = meta;
            pearlN = jN;
          }
        }
      }
    }

    if (hit == NONE) {
      if (!touched) return vec4(0.0);
      light += pass * surroundings(ro, rd);
      pass = vec3(0.0);
      break;
    }
    touched = touched || hit != MOUTH;

    vec3 p = ro + rd * t;

    // Volumetric scattering & absorption along the segment just travelled.
    if (medium == TEA) {
      marchTea(ro, rd, t, light, pass);
    } else if (medium == GLASS) {
      pass *= exp(-t * vec3(5.2, 2.5, 3.3));
    }

    if (hit == SCOOP) {
      light += pass * shadeScoop(p, scoopN, rd, scoopKind);
      pass = vec3(0.0);
      break;
    }
    if (hit == POURER) {
      light += pass * shadePourer(p, pourerN, rd, pourerIn);
      pass = vec3(0.0);
      break;
    }
    if (hit == STREAM) {
      light += pass * shadeStream(p, streamN, rd, streamU);
      pass = vec3(0.0);
      break;
    }
    if (hit == PEARL) {
      float kind = qMeta.x;
      if (kind < 0.5) {
        light += pass * shadePearl(p, pearlN, rd, which, medium == TEA ? 1.0 : 0.0);
        pass = vec3(0.0);
        break;
      }
      // True dual-interface ray-traced refraction & Beer-Lambert transmission
      vec3 nextRo;
      vec3 nextRd;
      traceTranslucentTopping(
        p,
        pearlN,
        rd,
        which,
        q,
        qMeta,
        medium == TEA ? 1.0 : 0.0,
        light,
        pass,
        nextRo,
        nextRd
      );
      ro = nextRo;
      rd = nextRd;
      if (max(pass.r, max(pass.g, pass.b)) < 0.008) break;
      continue;
    }
    if (hit == STRAW) {
      light += pass * shadeStraw(p, strawN, rd, bore);
      pass = vec3(0.0);
      break;
    }
    if (hit == ICE) {
      // Single-pass analytical wet translucent ice cube (zero TIR black spots!)
      float sub = smoothstep(teaTop - 0.001, teaTop + 0.004, p.y);
      float ndv = clamp(-dot(iceN, rd), 0.0, 1.0);
      float ndl = clamp(dot(iceN, SUN) * 0.65 + 0.35, 0.0, 1.0);
      vec3 r = reflect(rd, iceN);
      float f = mix(0.05, 0.015, sub) + mix(0.68, 0.20, sub) * pow(1.0 - ndv, 4.5);
      vec3 wetSpec = min(room(r), vec3(16.0)) * f;
      float glint = pow(max(dot(r, normalize(SUN + vec3(-0.18, -0.22, 0.65))), 0.0), 72.0);
      wetSpec += vec3(1.0, 0.96, 0.88) * (glint * (1.0 - sub * 0.6) + windowGlow(r) * 0.26 * (1.0 - sub));

      // Internal frosted ice scatter tinted warmly by the creamy milk tea beneath
      float thick = clamp((iceExit - t) / 0.018, 0.15, 1.0);
      vec3 teaTint = mix(uMilk.rgb, uMid.rgb, 0.22);
      vec3 frost = mix(vec3(0.88, 0.92, 0.96), teaTint * 1.06, 0.42 + 0.38 * sub);
      frost *= (0.58 + 0.52 * ndl) * (0.42 + 0.36 * thick);

      float opacity = mix(0.46, 0.34, sub) * thick;
      light += pass * (wetSpec + frost * opacity);
      pass *= (1.0 - opacity) * mix(vec3(0.92, 0.96, 0.99), vec3(0.96), sub);

      vec3 exitPt = ro + rd * (iceExit + EPS * 3.0);
      // Slight normal refraction kick as ray exits the ice into cavity or tea
      rd = normalize(rd - iceN * 0.055 * (1.0 - sub));
      ro = exitPt;
      bool insideCup = length(exitPt.xz) < innerRadius(max(exitPt.y, 0.0));
      if (insideCup) {
        medium = exitPt.y > teaTop ? TEA : CAVITY;
      }
      if (max(pass.r, max(pass.g, pass.b)) < 0.008) break;
      continue;
    }
    if (hit == MOUTH) {
      medium = medium == OUTSIDE ? CAVITY : OUTSIDE;
      ro = p + rd * EPS * 2.0;
      continue;
    }
    if (hit == FOOT) {
      vec3 wood = plate(plateUv(vec3(p.x * 1.08, p.y, p.z + 0.028)));
      float rim = smoothstep(0.50, 1.0, length(p.xz) / innerRadius(bottom));
      // Warm drink-tinted caustic glow transmitted into the thick glass base
      vec3 drinkGlow = mix(uMid.rgb, uSyrup.rgb, 0.5) * 0.22;
      light += pass * (wood * mix(0.44, 0.88, rim) + drinkGlow * (1.0 - rim));
      pass = vec3(0.0);
      break;
    }

    // Clear refractive boundary: glass outer/inner walls or milk-tea surface.
    float r = max(length(p.xz), 1e-6);
    vec3 radial = vec3(p.x / r, 0.0, p.z / r);
    vec3 n = normalize(vec3(radial.x, -k, radial.z));
    float n1 = 1.0;
    float n2 = 1.0;
    int next = OUTSIDE;
    float foam = 0.0;
    float bead = 0.0;

    if (hit == OUTER || hit == RIM) {
      if (hit == RIM) {
        float s = clamp((r - uCup.x) / WALL, 0.0, 1.0) * 2.0 - 1.0;
        n = normalize(radial * s * 0.95 + vec3(0.0, -sqrt(max(1.0 - s * s, 0.0)) - 0.12, 0.0));
      } else {
        n = normalize(n + vec3(0.0, -1.0, 0.0) * (1.0 - smoothstep(0.0, 0.0014, p.y)));
        n = normalize(n + vec3(0.0, 1.4, 0.0) * smoothstep(bottom - 0.0032, bottom, p.y));
        if (medium == OUTSIDE && step < 2) {
          float cold = smoothstep(teaTop - 0.006, teaTop + 0.014, p.y);
          bead = beads(p, n, 0.0052, 0.24 * cold);
          if (bead == 0.0) bead = beads(p, n, 0.0027, 0.30 * cold);
        }
      }
      if (medium == OUTSIDE) { n1 = 1.0; n2 = 1.51; next = GLASS; }
      else { n1 = 1.51; n2 = 1.0; next = OUTSIDE; n = -n; }
    } else if (hit == INNER || hit == FLOOR) {
      float into = p.y > teaTop ? 1.345 : 1.0;
      if (hit == FLOOR) n = vec3(0.0, 1.0, 0.0);
      if (hit == INNER && medium == GLASS && p.y > teaTop - 0.003) {
        // Rich caramelized tiger-stripes / taro puree / condensed-milk ribbons
        // painted onto the inside of the glass wall (translucent on front glass
        // so pearls right behind the stripes stay glossy and visible!).
        vec2 ws = wallStreaks(p);
        if (ws.x > 0.005) {
          float frontWeight = p.z > 0.0 ? 0.62 : 0.90;
          float sunSide = 0.66 + 0.38 * clamp(dot(radial.xz, normalize(SUN.xz)), -1.0, 1.0);
          if (uMid.w > 0.5 && uMid.w < 1.5) {
            vec3 milkCoat = vec3(0.94, 0.84, 0.68) * (0.84 * sunSide);
            float op = ws.x * 0.54 * frontWeight;
            light += pass * milkCoat * op;
            pass *= 1.0 - op * 0.85;
          } else if (uMid.w > 3.5 && uMid.w < 4.5) {
            vec3 matchaCoat = uMilk.rgb * (0.78 * sunSide);
            float op = ws.x * 0.58 * frontWeight;
            light += pass * matchaCoat * op;
            pass *= 1.0 - op * 0.82;
          } else {
            vec3 haloCol = uMid.rgb * (0.74 * sunSide);
            vec3 coreCol = uSyrup.rgb * (0.68 * sunSide);
            vec3 coatCol = mix(haloCol, coreCol, smoothstep(0.05, 0.72, ws.y));
            float op = clamp((ws.x * 0.52 + ws.y * 0.34) * frontWeight, 0.0, 0.76);
            light += pass * coatCol * op * 0.68;
            pass *= mix(vec3(1.0), clamp(coatCol * 1.5, vec3(0.06), vec3(1.0)), op * 0.78);
          }
        }
      }
      if (medium == GLASS) {
        n1 = 1.51; n2 = into; next = p.y > teaTop ? TEA : CAVITY;
      } else {
        n1 = into; n2 = 1.51; next = GLASS; n = -n;
      }
    } else {
      n = teaNormal(p, foam);
      if (medium == CAVITY) { n1 = 1.0; n2 = 1.345; next = TEA; }
      else { n1 = 1.345; n2 = 1.0; next = CAVITY; n = -n; }
    }

    float cosI = -dot(rd, n);
    if (cosI < 0.0) {
      n = normalize(n - rd * dot(rd, n) * 1.02);
      cosI = max(-dot(rd, n), 0.0);
    }
    vec3 bounced = reflect(rd, n);
    vec3 bent = refract(rd, n, n1 / n2);
    if (dot(bent, bent) < 0.5) {
      ro = p + bounced * EPS * 2.0;
      rd = bounced;
      pass *= 0.96;
      continue;
    }

    float f = fresnel(cosI, n1, n2);
    float seen = medium == OUTSIDE || hit == SURFACE ? 1.0 : 0.55;
    light += pass * f * seen * min(room(bounced), vec3(20.0));
    if (hit == OUTER && medium == OUTSIDE && step < 2) {
      float fade = smoothstep(0.005, 0.020, p.y) *
                   (1.0 - smoothstep(bottom - 0.038, bottom - 0.010, p.y));
      light += pass * vec3(1.0, 0.96, 0.89) * windowGlow(bounced) * fade * 0.23;
    }
    pass *= 1.0 - f;

    if (hit == SURFACE && medium == CAVITY) {
      // Creamy opaque milk-tea top sheen + micro-foam ring
      vec3 topCol = sampleTeaAlbedo(p + vec3(0.0, 0.0015, 0.0));
      float sunTop = 0.76 + 0.20 * clamp(dot(p.xz / max(innerRadius(p.y), 0.01), normalize(SUN.xz)), -1.0, 1.0);
      vec3 foamCol = mix(uMilk.rgb, vec3(0.95, 0.90, 0.82), 0.45) * 0.92;
      float surfaceCream = clamp(0.26 + foam * 0.62, 0.0, 0.90);
      light += pass * mix(topCol * sunTop, foamCol, foam) * surfaceCream;
      pass *= 1.0 - surfaceCream * 0.80;
    }

    ro = p + bent * EPS * 2.0;
    rd = bent;
    medium = next;
    if (max(pass.r, max(pass.g, pass.b)) < 0.006) break;
  }
  light += pass * mix(uSyrup.rgb, vec3(0.18, 0.11, 0.07), 0.35);
  return vec4(light, 1.0);
}

vec3 finish(vec3 c) {
  // Smooth AgX-like highlight shoulder so creamy whites never clip harsh/flat
  vec3 high = max(c - 0.70, 0.0);
  c = min(c, 0.70) + 0.30 * (1.0 - exp(-high / 0.32));
  return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec4 sum = vec4(0.0);
  int samples = int(uTea.z);
  for (int s = 0; s < 4; s++) {
    if (s >= samples) break;
    vec2 jitter = vec2(0.0);
    if (samples > 1) {
      if (s == 0) jitter = vec2(-0.125, -0.375);
      else if (s == 1) jitter = vec2(0.375, -0.125);
      else if (s == 2) jitter = vec2(0.125, 0.375);
      else jitter = vec2(-0.375, 0.125);
      if (samples == 2 && s == 1) jitter = vec2(0.125, 0.375);
    }
    vec2 uv = (frag + jitter * uLens.w - uPlateRect.xy) / uPlateRect.zw;
    float sx = (uv.x - 0.5) * 2.0 * uLens.x * uLens.y;
    float sy = (0.5 - uv.y) * 2.0 * uLens.x;
    vec3 rd = normalize(vec3(sx,
                             uCamera.z - sy * uCamera.w,
                             -uCamera.w - sy * uCamera.z));
    vec4 c = trace(vec3(0.0, uCamera.x, uCamera.y), rd);
    sum += vec4(finish(c.rgb) * c.a, c.a);
  }
  fragColor = sum / float(samples);
}
