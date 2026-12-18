/**
 * RidePlot Edge API Gateway (Cloudflare Worker)
 * Powers:
 *  - POST /api/route            (Valhalla multi-profile cycling routing + OSM surface/waytype + LTS + ClimbPro + Weather)
 *  - POST /api/weather-timeline (Open-Meteo time-warped headwind/tailwind & rain forecast along any route)
 *  - POST /api/poi-corridor     (Overpass mirror-resilient water/cafe/bike-shop/repair/restroom corridor search)
 *  - POST /api/beacon           (KV-persisted Live Safety Beacon update)
 *  - GET  /api/beacon/:token    (KV Live Safety Beacon JSON feed)
 *  - GET  /live/:token          (Live Safety Beacon mobile tracking map page)
 *  - GET  /health               (Service health check)
 */

const VALHALLA_BASE = "https://valhalla1.openstreetmap.de";
const OPEN_METEO_BASE = "https://api.open-meteo.com/v1/forecast";
const OVERPASS_MIRRORS = [
  "https://overpass.kumi.systems/api/interpreter",
  "https://lz4.overpass-api.de/api/interpreter",
  "https://overpass-api.de/api/interpreter",
];

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization",
};

function jsonResponse(payload, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      ...CORS_HEADERS,
    },
  });
}

function htmlResponse(html, status = 200) {
  return new Response(html, {
    status,
    headers: {
      "Content-Type": "text/html; charset=utf-8",
      ...CORS_HEADERS,
    },
  });
}

// Decode Valhalla precision-6 encoded polyline -> [{lat, lon}]
function decodePolyline6(str) {
  let index = 0;
  let lat = 0;
  let lon = 0;
  const coords = [];
  while (index < str.length) {
    let b, shift = 0, result = 0;
    do {
      b = str.charCodeAt(index++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20);
    lat += (result & 1) ? ~(result >> 1) : (result >> 1);

    shift = 0;
    result = 0;
    do {
      b = str.charCodeAt(index++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20);
    lon += (result & 1) ? ~(result >> 1) : (result >> 1);

    coords.push({ lat: lat / 1e6, lon: lon / 1e6 });
  }
  return coords;
}

function haversineMeters(a, b) {
  const R = 6371000;
  const toRad = (d) => (d * Math.PI) / 180;
  const dLat = toRad(b.lat - a.lat);
  const dLon = toRad(b.lon - a.lon);
  const s1 = Math.sin(dLat / 2);
  const s2 = Math.sin(dLon / 2);
  const h = s1 * s1 + Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * s2 * s2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
}

function bearingDegrees(a, b) {
  const toRad = (d) => (d * Math.PI) / 180;
  const toDeg = (r) => (r * 180) / Math.PI;
  const lat1 = toRad(a.lat);
  const lat2 = toRad(b.lat);
  const dLon = toRad(b.lon - a.lon);
  const y = Math.sin(dLon) * Math.cos(lat2);
  const x = Math.cos(lat1) * Math.sin(lat2) - Math.sin(lat1) * Math.cos(lat2) * Math.cos(dLon);
  return (toDeg(Math.atan2(y, x)) + 360) % 360;
}

function getValhallaCosting(profile, avgSpeedMph) {
  const kph = Math.max(8, Math.min(45, (avgSpeedMph || 14) * 1.60934));
  switch ((profile || "road").toLowerCase()) {
    case "gravel":
      return {
        bicycle_type: "Cross",
        use_roads: 0.22,
        use_hills: 0.55,
        avoid_bad_surfaces: 0.15,
        cycling_speed: Math.min(kph, 24),
      };
    case "mtb":
      return {
        bicycle_type: "Mountain",
        use_roads: 0.05,
        use_hills: 0.7,
        avoid_bad_surfaces: 0.0,
        cycling_speed: Math.min(kph, 18),
      };
    case "quiet":
      return {
        bicycle_type: "Hybrid",
        use_roads: 0.05,
        use_hills: 0.35,
        avoid_bad_surfaces: 0.75,
        cycling_speed: Math.min(kph, 22),
      };
    case "ebike":
      return {
        bicycle_type: "Hybrid",
        use_roads: 0.35,
        use_hills: 0.9,
        avoid_bad_surfaces: 0.7,
        cycling_speed: Math.max(kph, 25),
      };
    case "road":
    default:
      return {
        bicycle_type: "Road",
        use_roads: 0.45,
        use_hills: 0.5,
        avoid_bad_surfaces: 0.92,
        cycling_speed: kph,
      };
  }
}

function normalizeSurface(raw) {
  switch (raw) {
    case "paved_smooth":
    case "paved":
      return "paved";
    case "paved_rough":
      return "paved_rough";
    case "compacted":
      return "gravel";
    case "dirt":
    case "gravel":
      return "dirt";
    case "path":
    case "impassable":
      return "singletrack";
    default:
      return "unknown";
  }
}

function normalizeWaytype(use, roadClass, cycleLane) {
  if (use === "cycleway" || (cycleLane && cycleLane !== "none")) return "cycleway";
  if (use === "track") return "track";
  if (use === "footway" || use === "path" || use === "bridleway" || use === "steps") return "trail";
  if (roadClass === "residential" || roadClass === "unclassified" || roadClass === "living_street" || roadClass === "service") {
    return "quiet_road";
  }
  if (roadClass === "tertiary" || roadClass === "secondary" || roadClass === "primary" || roadClass === "trunk") {
    return "main_road";
  }
  return "other";
}

function computeEdgeLTS(edge) {
  const use = edge.use || "road";
  const rc = edge.road_class || "unclassified";
  const lane = edge.cycle_lane || "none";
  const speed = edge.speed_limit || 0;
  const shoulder = Boolean(edge.shoulder);

  if (use === "cycleway" || use === "path" || use === "track" || use === "footway" || lane === "separated") {
    return 1.0;
  }
  if (rc === "residential" || rc === "living_street" || rc === "service") {
    return speed > 45 ? 2.0 : 1.3;
  }
  if (lane === "dedicated" || lane === "shared") {
    return speed >= 65 ? 2.8 : 2.0;
  }
  if (rc === "unclassified" || rc === "tertiary") {
    if (shoulder) return 2.1;
    return speed >= 70 ? 3.1 : 2.4;
  }
  if (rc === "secondary") {
    return shoulder ? 2.9 : 3.5;
  }
  if (rc === "primary" || rc === "trunk" || rc === "motorway") {
    return shoulder ? 3.4 : 4.0;
  }
  return 2.2;
}

function downsampleCoordinates(coords, maxPoints) {
  if (coords.length <= maxPoints) {
    return coords.map((c, idx) => ({ ...c, origIndex: idx }));
  }
  const sampled = [];
  const step = (coords.length - 1) / (maxPoints - 1);
  for (let i = 0; i < maxPoints; i++) {
    const idx = Math.min(coords.length - 1, Math.round(i * step));
    sampled.push({ ...coords[idx], origIndex: idx });
  }
  return sampled;
}

function detectClimbs(points) {
  // points: [{lat, lon, ele, cumDist}]
  if (!points || points.length < 4) return [];

  // Smooth elevation with 5-point moving average to dampen DEM micro-jitter
  const smoothed = points.map((p, i) => {
    let sum = 0, count = 0;
    for (let k = Math.max(0, i - 2); k <= Math.min(points.length - 1, i + 2); k++) {
      sum += points[k].ele;
      count++;
    }
    return { ...p, smoothEle: sum / count };
  });

  // Compute segment grades
  const segGrades = [];
  for (let i = 1; i < smoothed.length; i++) {
    const dist = Math.max(1, smoothed[i].cumDist - smoothed[i - 1].cumDist);
    const dEle = smoothed[i].smoothEle - smoothed[i - 1].smoothEle;
    segGrades.push((dEle / dist) * 100);
  }

  // Group ascending runs (grade >= 1.5%), merging short dips <= 200m
  const rawRuns = [];
  let inRun = false;
  let startIdx = 0;
  let lastClimbIdx = 0;

  for (let i = 0; i < segGrades.length; i++) {
    if (segGrades[i] >= 1.8) {
      if (!inRun) {
        inRun = true;
        startIdx = i;
      }
      lastClimbIdx = i + 1;
    } else if (inRun) {
      const gapDist = smoothed[i + 1].cumDist - smoothed[lastClimbIdx].cumDist;
      if (gapDist > 220 || segGrades[i] < -3.5) {
        rawRuns.push([startIdx, lastClimbIdx]);
        inRun = false;
      }
    }
  }
  if (inRun) rawRuns.push([startIdx, lastClimbIdx]);

  const climbs = [];
  let climbNum = 1;

  for (const [s, e] of rawRuns) {
    const lengthM = smoothed[e].cumDist - smoothed[s].cumDist;
    const gainM = smoothed[e].smoothEle - smoothed[s].smoothEle;
    if (lengthM < 350 || gainM < 22) continue;

    const avgGrade = (gainM / lengthM) * 100;
    if (avgGrade < 2.5) continue;

    let maxGrade = avgGrade;
    for (let k = s; k < e; k++) {
      if (segGrades[k] > maxGrade) maxGrade = segGrades[k];
    }
    maxGrade = Math.min(maxGrade, 28);

    // Classic Fiets / ClimbPro difficulty index
    const score = lengthM * Math.pow(avgGrade / 100, 2) * 1000;
    let category = "Cat 4";
    if (score >= 800) category = "HC";
    else if (score >= 450) category = "Cat 1";
    else if (score >= 220) category = "Cat 2";
    else if (score >= 95) category = "Cat 3";
    else if (score >= 35) category = "Cat 4";
    else category = "Climb";

    // Slice into up to 16 profile bars for live ClimbPro visualization
    const sliceCount = Math.min(16, Math.max(4, Math.round(lengthM / 120)));
    const profileSlices = [];
    for (let b = 0; b < sliceCount; b++) {
      const targetStart = smoothed[s].cumDist + (lengthM * b) / sliceCount;
      const targetEnd = smoothed[s].cumDist + (lengthM * (b + 1)) / sliceCount;
      const pA = smoothed.find((p) => p.cumDist >= targetStart) || smoothed[s];
      const pB = smoothed.find((p) => p.cumDist >= targetEnd) || smoothed[e];
      const segD = Math.max(1, pB.cumDist - pA.cumDist);
      const segG = ((pB.smoothEle - pA.smoothEle) / segD) * 100;
      profileSlices.push({
        startDistMeters: Math.round(targetStart),
        endDistMeters: Math.round(targetEnd),
        elevationMeters: Math.round(pB.smoothEle * 10) / 10,
        gradePct: Math.round(segG * 10) / 10,
      });
    }

    climbs.push({
      id: `climb-${climbNum}`,
      name: `Climb ${climbNum} (${category})`,
      category,
      startDistMeters: Math.round(smoothed[s].cumDist),
      endDistMeters: Math.round(smoothed[e].cumDist),
      lengthMeters: Math.round(lengthM),
      elevationGainMeters: Math.round(gainM),
      avgGradePct: Math.round(avgGrade * 10) / 10,
      maxGradePct: Math.round(maxGrade * 10) / 10,
      climbScore: Math.round(score),
      startLat: smoothed[s].lat,
      startLon: smoothed[s].lon,
      summitLat: smoothed[e].lat,
      summitLon: smoothed[e].lon,
      profileSlices,
    });
    climbNum++;
  }

  return climbs;
}

async function computeWeatherTimeline(points, avgSpeedMph = 14, startTimeISO = null) {
  if (!points || points.length < 2) {
    return { samples: [], summary: { headwindPct: 0, tailwindPct: 0, crosswindPct: 0, maxWindMph: 0, maxRainProb: 0 } };
  }

  const speedMps = Math.max(2.2, (avgSpeedMph || 14) * 0.44704);
  const startMs = startTimeISO ? Date.parse(startTimeISO) : Date.now();
  const baseMs = Number.isNaN(startMs) ? Date.now() : startMs;

  const sampleCount = Math.min(8, Math.max(2, Math.ceil((points[points.length - 1].cumDist || 1000) / 8000)));
  const sampled = downsampleCoordinates(points, sampleCount);

  const lats = sampled.map((p) => p.lat.toFixed(4)).join(",");
  const lons = sampled.map((p) => p.lon.toFixed(4)).join(",");
  const url = `${OPEN_METEO_BASE}?latitude=${lats}&longitude=${lons}&hourly=wind_speed_10m,wind_direction_10m,temperature_2m,precipitation_probability,weather_code&wind_speed_unit=mph&temperature_unit=fahrenheit&timezone=auto&forecast_days=2`;

  const resp = await fetch(url, { headers: { "User-Agent": "RidePlot-Edge/1.0" } });
  if (!resp.ok) {
    return { samples: [], summary: { headwindPct: 0, tailwindPct: 0, crosswindPct: 0, maxWindMph: 0, maxRainProb: 0 } };
  }
  const raw = await resp.json();
  const list = Array.isArray(raw) ? raw : [raw];

  const samples = [];
  let headCount = 0, tailCount = 0, crossCount = 0;
  let maxWind = 0, maxRain = 0;

  for (let i = 0; i < sampled.length; i++) {
    const pt = sampled[i];
    const nextPt = sampled[Math.min(sampled.length - 1, i + 1)];
    const prevPt = sampled[Math.max(0, i - 1)];
    const legBearing = i < sampled.length - 1 ? bearingDegrees(pt, nextPt) : bearingDegrees(prevPt, pt);

    const etaMs = baseMs + ((pt.cumDist || 0) / speedMps) * 1000;
    const fc = list[i] || list[0];
    const times = fc?.hourly?.time || [];
    let bestIdx = 0;
    let bestDiff = Infinity;
    for (let t = 0; t < times.length; t++) {
      const diff = Math.abs(Date.parse(times[t] + "Z") - etaMs);
      if (diff < bestDiff) {
        bestDiff = diff;
        bestIdx = t;
      }
    }

    const windSpeedMph = fc?.hourly?.wind_speed_10m?.[bestIdx] ?? 0;
    const windFromDeg = fc?.hourly?.wind_direction_10m?.[bestIdx] ?? 0;
    const tempF = fc?.hourly?.temperature_2m?.[bestIdx] ?? 60;
    const precipProb = fc?.hourly?.precipitation_probability?.[bestIdx] ?? 0;
    const weatherCode = fc?.hourly?.weather_code?.[bestIdx] ?? 0;

    // Meteorological windFromDeg is where wind blows FROM.
    // If windFromDeg == legBearing => direct HEADWIND (0 deg diff).
    // If |windFromDeg - legBearing| == 180 => direct TAILWIND.
    let diff = Math.abs(((windFromDeg - legBearing + 540) % 360) - 180);
    // diff = 0 => blowing straight into face (headwind); diff = 180 => blowing from behind (tailwind)
    let windEffect = "crosswind";
    if (diff <= 50) {
      windEffect = "headwind";
      headCount++;
    } else if (diff >= 130) {
      windEffect = "tailwind";
      tailCount++;
    } else {
      crossCount++;
    }

    maxWind = Math.max(maxWind, windSpeedMph);
    maxRain = Math.max(maxRain, precipProb);

    samples.push({
      distanceMeters: Math.round(pt.cumDist || 0),
      lat: pt.lat,
      lon: pt.lon,
      etaISO: new Date(etaMs).toISOString(),
      legBearingDeg: Math.round(legBearing),
      windSpeedMph: Math.round(windSpeedMph * 10) / 10,
      windFromDeg: Math.round(windFromDeg),
      windEffect,
      tempF: Math.round(tempF),
      precipProbPct: Math.round(precipProb),
      weatherCode,
    });
  }

  const total = Math.max(1, samples.length);
  return {
    samples,
    summary: {
      headwindPct: Math.round((headCount / total) * 100),
      tailwindPct: Math.round((tailCount / total) * 100),
      crosswindPct: Math.round((crossCount / total) * 100),
      maxWindMph: Math.round(maxWind * 10) / 10,
      maxRainProb: Math.round(maxRain),
    },
  };
}

async function handleRoute(request) {
  const body = await request.json();
  const waypoints = body.waypoints || [];
  if (waypoints.length < 2) {
    return jsonResponse({ error: "At least 2 waypoints are required." }, 400);
  }

  const profile = body.profile || "road";
  const avgSpeedMph = body.avgSpeedMph || 14;
  const startTimeISO = body.startTimeISO || null;
  const costingOpts = getValhallaCosting(profile, avgSpeedMph);

  // 1. Primary Route Query to Valhalla
  const routePayload = {
    locations: waypoints.map((w) => ({
      lat: Number(w.lat),
      lon: Number(w.lon),
      type: "break",
    })),
    costing: "bicycle",
    costing_options: { bicycle: costingOpts },
    directions_options: { units: "miles", language: "en-US" },
  };

  const routeResp = await fetch(`${VALHALLA_BASE}/route`, {
    method: "POST",
    headers: { "Content-Type": "application/json", "User-Agent": "RidePlot-Edge/1.0" },
    body: JSON.stringify(routePayload),
  });

  if (!routeResp.ok) {
    const errText = await routeResp.text();
    return jsonResponse({ error: "Upstream cycling router error", detail: errText.slice(0, 300) }, 502);
  }

  const routeData = await routeResp.json();
  const legs = routeData?.trip?.legs || [];
  if (legs.length === 0) {
    return jsonResponse({ error: "No cycling route found between waypoints." }, 404);
  }

  // Merge all legs into unified coordinate list + cues
  const fullCoords = [];
  const cues = [];
  let runningDistMeters = 0;

  for (let lIdx = 0; lIdx < legs.length; lIdx++) {
    const leg = legs[lIdx];
    const legCoords = decodePolyline6(leg.shape);
    const legStartOffset = fullCoords.length;

    // Precompute cumulative distance within this leg for cue mapping
    const legCumDist = [0];
    for (let i = 1; i < legCoords.length; i++) {
      legCumDist.push(legCumDist[i - 1] + haversineMeters(legCoords[i - 1], legCoords[i]));
    }

    for (let i = 0; i < legCoords.length; i++) {
      if (lIdx > 0 && i === 0) continue; // avoid duplicate junction point
      fullCoords.push(legCoords[i]);
    }

    for (const m of leg.maneuvers || []) {
      const idx = Math.min(legCoords.length - 1, m.begin_shape_index || 0);
      const pt = legCoords[idx];
      cues.push({
        id: `cue-${cues.length + 1}`,
        index: legStartOffset + idx,
        distanceFromStartMeters: Math.round(runningDistMeters + (legCumDist[idx] || 0)),
        instruction: m.instruction || "Continue",
        verbalInstruction: m.verbal_pre_transition_instruction || m.instruction || "Continue",
        streetNames: m.street_names || [],
        maneuverType: m.type || 0,
        lat: pt.lat,
        lon: pt.lon,
        isCustom: false,
      });
    }

    runningDistMeters += legCumDist[legCumDist.length - 1] || 0;
  }

  // Compute cumulative distance along full route
  const cumDists = [0];
  for (let i = 1; i < fullCoords.length; i++) {
    cumDists.push(cumDists[i - 1] + haversineMeters(fullCoords[i - 1], fullCoords[i]));
  }
  const totalDistMeters = cumDists[cumDists.length - 1] || 1;

  // 2. Parallel Enrichment: Valhalla /height + /trace_attributes + Open-Meteo Weather
  const heightSample = downsampleCoordinates(
    fullCoords.map((c, i) => ({ lat: c.lat, lon: c.lon, cumDist: cumDists[i] })),
    180
  );
  const traceSample = downsampleCoordinates(fullCoords, 280);

  const [heightResult, traceResult, weatherResult] = await Promise.allSettled([
    fetch(`${VALHALLA_BASE}/height`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "User-Agent": "RidePlot-Edge/1.0" },
      body: JSON.stringify({
        shape: heightSample.map((p) => ({ lat: p.lat, lon: p.lon })),
        range: true,
      }),
    }).then((r) => (r.ok ? r.json() : null)),

    fetch(`${VALHALLA_BASE}/trace_attributes`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "User-Agent": "RidePlot-Edge/1.0" },
      body: JSON.stringify({
        shape: traceSample.map((p) => ({ lat: p.lat, lon: p.lon })),
        costing: "bicycle",
        shape_match: "map_snap",
        filters: {
          attributes: [
            "edge.surface",
            "edge.use",
            "edge.road_class",
            "edge.cycle_lane",
            "edge.shoulder",
            "edge.length",
            "edge.speed_limit",
            "edge.weighted_grade",
            "edge.begin_shape_index",
            "edge.end_shape_index",
          ],
          action: "include",
        },
      }),
    }).then((r) => (r.ok ? r.json() : null)),

    computeWeatherTimeline(
      fullCoords.map((c, i) => ({ lat: c.lat, lon: c.lon, cumDist: cumDists[i] })),
      avgSpeedMph,
      startTimeISO
    ),
  ]);

  // Process Elevation + Gain/Loss + Climbs
  const rangeHeight = heightResult.status === "fulfilled" ? heightResult.value?.range_height : null;
  const elevationProfile = [];
  let elevGain = 0;
  let elevLoss = 0;

  if (Array.isArray(rangeHeight) && rangeHeight.length === heightSample.length) {
    for (let i = 0; i < heightSample.length; i++) {
      const ele = Number(rangeHeight[i]?.[1] ?? 0);
      const pt = heightSample[i];
      let gradePct = 0;
      if (i > 0) {
        const dEle = ele - elevationProfile[i - 1].ele;
        const dDist = Math.max(1, pt.cumDist - elevationProfile[i - 1].cumDist);
        gradePct = Math.max(-30, Math.min(30, (dEle / dDist) * 100));
        if (dEle > 0.6) elevGain += dEle;
        else if (dEle < -0.6) elevLoss += Math.abs(dEle);
      }
      elevationProfile.push({
        lat: pt.lat,
        lon: pt.lon,
        ele: Math.round(ele * 10) / 10,
        cumDist: Math.round(pt.cumDist),
        gradePct: Math.round(gradePct * 10) / 10,
      });
    }
  } else {
    for (const pt of heightSample) {
      elevationProfile.push({ lat: pt.lat, lon: pt.lon, ele: 0, cumDist: Math.round(pt.cumDist), gradePct: 0 });
    }
  }

  const climbs = detectClimbs(elevationProfile);

  // Process Komoot-style Surface Breakdown, Waytype Breakdown, and LTS Traffic Stress
  const surfaceMeters = {};
  const waytypeMeters = {};
  let ltsWeightedSum = 0;
  let edgeTotalMeters = 0;
  const edges = traceResult.status === "fulfilled" ? traceResult.value?.edges || [] : [];

  for (const edge of edges) {
    const lenM = Math.max(1, (edge.length || 0.01) * 1000);
    const surf = normalizeSurface(edge.surface);
    const wt = normalizeWaytype(edge.use, edge.road_class, edge.cycle_lane);
    const lts = computeEdgeLTS(edge);

    surfaceMeters[surf] = (surfaceMeters[surf] || 0) + lenM;
    waytypeMeters[wt] = (waytypeMeters[wt] || 0) + lenM;
    ltsWeightedSum += lts * lenM;
    edgeTotalMeters += lenM;
  }

  const denom = Math.max(1, edgeTotalMeters);
  const surfaceBreakdown = Object.entries(surfaceMeters)
    .map(([type, meters]) => ({
      type,
      distanceMeters: Math.round((meters / denom) * totalDistMeters),
      percentage: Math.round((meters / denom) * 1000) / 10,
    }))
    .sort((a, b) => b.percentage - a.percentage);

  const waytypeBreakdown = Object.entries(waytypeMeters)
    .map(([type, meters]) => ({
      type,
      distanceMeters: Math.round((meters / denom) * totalDistMeters),
      percentage: Math.round((meters / denom) * 1000) / 10,
    }))
    .sort((a, b) => b.percentage - a.percentage);

  if (surfaceBreakdown.length === 0) {
    surfaceBreakdown.push({ type: "paved", distanceMeters: Math.round(totalDistMeters), percentage: 100 });
  }
  if (waytypeBreakdown.length === 0) {
    waytypeBreakdown.push({ type: "quiet_road", distanceMeters: Math.round(totalDistMeters), percentage: 100 });
  }

  const trafficStressScore = edgeTotalMeters > 0
    ? Math.round((ltsWeightedSum / edgeTotalMeters) * 100) / 100
    : 2.0;

  const weather = weatherResult.status === "fulfilled"
    ? weatherResult.value
    : { samples: [], summary: { headwindPct: 0, tailwindPct: 0, crosswindPct: 0, maxWindMph: 0, maxRainProb: 0 } };

  // Downsample geometry gently only if massive (> 2500 vertices) so mobile JSON stays ultra-snappy
  const geometryOut = downsampleCoordinates(
    fullCoords.map((c, i) => ({ lat: Math.round(c.lat * 1e6) / 1e6, lon: Math.round(c.lon * 1e6) / 1e6, cumDist: Math.round(cumDists[i]) })),
    2200
  ).map(({ lat, lon, cumDist }) => ({ lat, lon, cumDist }));

  return jsonResponse({
    profile,
    distanceMeters: Math.round(totalDistMeters),
    estimatedDurationSeconds: Math.round((totalDistMeters / Math.max(2.2, avgSpeedMph * 0.44704))),
    elevationGainMeters: Math.round(elevGain),
    elevationLossMeters: Math.round(elevLoss),
    trafficStressScore,
    geometry: geometryOut,
    elevationProfile,
    surfaceBreakdown,
    waytypeBreakdown,
    climbs,
    cues,
    weather,
  });
}

async function handleWeatherTimeline(request) {
  const body = await request.json();
  const points = body.points || [];
  if (points.length < 2) {
    return jsonResponse({ error: "At least 2 route points are required." }, 400);
  }
  const weather = await computeWeatherTimeline(points, body.avgSpeedMph || 14, body.startTimeISO || null);
  return jsonResponse(weather);
}

async function handlePoiCorridor(request) {
  const body = await request.json();
  const points = body.points || [];
  const radiusMeters = Math.min(2000, Math.max(200, body.radiusMeters || 900));
  if (points.length < 2) {
    return jsonResponse({ error: "Route points required." }, 400);
  }

  let minLat = 90, maxLat = -90, minLon = 180, maxLon = -180;
  for (const p of points) {
    minLat = Math.min(minLat, p.lat);
    maxLat = Math.max(maxLat, p.lat);
    minLon = Math.min(minLon, p.lon);
    maxLon = Math.max(maxLon, p.lon);
  }
  const pad = 0.012;
  const bbox = `${(minLon - pad).toFixed(5)},${(minLat - pad).toFixed(5)},${(maxLon + pad).toFixed(5)},${(maxLat + pad).toFixed(5)}`;
  const midLat = ((minLat + maxLat) / 2).toFixed(5);
  const midLon = ((minLon + maxLon) / 2).toFixed(5);

  const queries = [
    { q: "cafe", category: "cafe" },
    { q: "bike shop", category: "bike_shop" },
    { q: "park", category: "water" },
  ];

  const routeCheckpoints = downsampleCoordinates(points, 120);
  const seen = new Set();
  const pois = [];
  const viewbox = `${(minLon - pad).toFixed(5)},${(maxLat + pad).toFixed(5)},${(maxLon + pad).toFixed(5)},${(minLat - pad).toFixed(5)}`;

  const responses = await Promise.allSettled(
    queries.map(async ({ q, category }) => {
      const url = `https://nominatim.openstreetmap.org/search?format=jsonv2&q=${encodeURIComponent(q)}&viewbox=${viewbox}&bounded=1&limit=12`;
      const resp = await fetch(url, {
        headers: {
          "User-Agent": "RidePlot-iOS-Edge/1.0 (mohalex@gmail.com)",
          "Accept": "application/json",
        },
      });
      if (!resp.ok) return { category, items: [] };
      const data = await resp.json();
      return { category, items: Array.isArray(data) ? data : [] };
    })
  );

  for (const res of responses) {
    if (res.status !== "fulfilled") continue;
    const { category, items } = res.value;
    for (const item of items) {
      const lat = Number(item.lat);
      const lon = Number(item.lon);
      if (Number.isNaN(lat) || Number.isNaN(lon)) continue;
      const pt = { lat, lon };
      const key = `${item.place_id || ""}-${lat.toFixed(4)}-${lon.toFixed(4)}`;
      if (seen.has(key)) continue;

      let minDist = Infinity;
      let nearestCumDist = 0;
      for (const cp of routeCheckpoints) {
        const d = haversineMeters(pt, cp);
        if (d < minDist) {
          minDist = d;
          nearestCumDist = cp.cumDist || 0;
        }
      }
      if (minDist <= radiusMeters) {
        seen.add(key);
        const title = (item.name || item.display_name || category).split(",")[0].trim();
        pois.push({
          id: `poi-${item.place_id || seen.size}`,
          name: title || category,
          category,
          lat,
          lon,
          distanceOffRouteMeters: Math.round(minDist),
          distanceAlongRouteMeters: Math.round(nearestCumDist),
        });
      }
    }
  }

  pois.sort((a, b) => a.distanceAlongRouteMeters - b.distanceAlongRouteMeters);
  return jsonResponse({ pois: pois.slice(0, 50), source: "nominatim.openstreetmap.org" });
}

async function handleBeaconPost(request, env) {
  const body = await request.json();
  const token = (body.token || crypto.randomUUID().slice(0, 10)).replace(/[^a-zA-Z0-9_-]/g, "");
  const record = {
    token,
    riderName: (body.riderName || "RidePlot Cyclist").slice(0, 60),
    lat: Number(body.lat),
    lon: Number(body.lon),
    speedMph: Number(body.speedMph || 0),
    elevationFt: Number(body.elevationFt || 0),
    distanceMi: Number(body.distanceMi || 0),
    batteryPct: Number(body.batteryPct ?? -1),
    isActive: body.isActive !== false,
    updatedAt: new Date().toISOString(),
  };

  await env.RIDEPLOT_BEACON.put(`beacon:${token}`, JSON.stringify(record), { expirationTtl: 86400 });
  const origin = new URL(request.url).origin;
  return jsonResponse({ ok: true, token, liveUrl: `${origin}/live/${token}`, record });
}

async function handleBeaconGet(token, env) {
  const clean = token.replace(/[^a-zA-Z0-9_-]/g, "");
  const raw = await env.RIDEPLOT_BEACON.get(`beacon:${clean}`);
  if (!raw) return jsonResponse({ error: "Beacon session not found or expired." }, 404);
  return jsonResponse(JSON.parse(raw));
}

function renderLiveBeaconPage(token) {
  const clean = token.replace(/[^a-zA-Z0-9_-]/g, "");
  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>RidePlot Live Safety Beacon</title>
  <link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
  <style>
    body { margin: 0; background: #0B1018; color: #F8FAFC; font-family: -apple-system, BlinkMacSystemFont, sans-serif; }
    #map { height: 72vh; width: 100vw; }
    .hud { padding: 16px 20px; display: grid; grid-template-columns: repeat(3, 1fr); gap: 12px; background: #111827; border-top: 1px solid #1F2937; }
    .card { background: #1A2332; border-radius: 12px; padding: 12px; text-align: center; }
    .label { font-size: 11px; text-transform: uppercase; letter-spacing: 0.08em; color: #94A3B8; }
    .val { font-size: 22px; font-weight: 700; color: #FF7A00; margin-top: 4px; }
    .hdr { padding: 12px 18px; display: flex; justify-content: space-between; align-items: center; background: #0B1018; border-bottom: 1px solid #1E293B; }
    .pill { background: #064E3B; color: #34D399; padding: 4px 10px; border-radius: 999px; font-size: 12px; font-weight: 600; }
  </style>
</head>
<body>
  <div class="hdr">
    <div><strong>RidePlot</strong> Live Safety Beacon · <span id="rider">Loading...</span></div>
    <span class="pill" id="status">LIVE</span>
  </div>
  <div id="map"></div>
  <div class="hud">
    <div class="card"><div class="label">Speed</div><div class="val" id="spd">--</div></div>
    <div class="card"><div class="label">Distance</div><div class="val" id="dist">--</div></div>
    <div class="card"><div class="label">Battery</div><div class="val" id="bat">--</div></div>
  </div>
  <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
  <script>
    const token = ${JSON.stringify(clean)};
    const map = L.map('map').setView([47.53, -122.03], 13);
    L.tileLayer('https://{s}.tile-cyclosm.openstreetmap.fr/cyclosm/{z}/{x}/{y}.png', { maxZoom: 18, attribution: 'CyclOSM / OSM' }).addTo(map);
    let marker = null;
    async function poll() {
      try {
        const res = await fetch('/api/beacon/' + token);
        if (!res.ok) { document.getElementById('status').textContent = 'ENDED'; return; }
        const d = await res.json();
        document.getElementById('rider').textContent = d.riderName;
        document.getElementById('spd').textContent = d.speedMph.toFixed(1) + ' mph';
        document.getElementById('dist').textContent = d.distanceMi.toFixed(1) + ' mi';
        document.getElementById('bat').textContent = d.batteryPct >= 0 ? d.batteryPct + '%' : '--';
        document.getElementById('status').textContent = d.isActive ? 'LIVE' : 'FINISHED';
        if (!marker) {
          marker = L.circleMarker([d.lat, d.lon], { radius: 9, color: '#00E5FF', fillColor: '#FF5A1F', fillOpacity: 1, weight: 3 }).addTo(map);
          map.setView([d.lat, d.lon], 14);
        } else {
          marker.setLatLng([d.lat, d.lon]);
          map.panTo([d.lat, d.lon]);
        }
      } catch (e) {}
    }
    poll();
    setInterval(poll, 8000);
  </script>
</body>
</html>`;
}

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const url = new URL(request.url);
    const path = url.pathname;

    try {
      if (path === "/" || path === "/health") {
        return jsonResponse({
          service: "RidePlot Edge API Gateway",
          version: "1.0.0",
          status: "ok",
          endpoints: [
            "POST /api/route",
            "POST /api/weather-timeline",
            "POST /api/poi-corridor",
            "POST /api/beacon",
            "GET /api/beacon/:token",
            "GET /live/:token",
          ],
        });
      }

      if (path === "/api/route" && request.method === "POST") {
        return await handleRoute(request);
      }
      if (path === "/api/weather-timeline" && request.method === "POST") {
        return await handleWeatherTimeline(request);
      }
      if (path === "/api/poi-corridor" && request.method === "POST") {
        return await handlePoiCorridor(request);
      }
      if (path === "/api/beacon" && request.method === "POST") {
        return await handleBeaconPost(request, env);
      }
      if (path.startsWith("/api/beacon/") && request.method === "GET") {
        return await handleBeaconGet(path.replace("/api/beacon/", ""), env);
      }
      if (path.startsWith("/live/") && request.method === "GET") {
        return htmlResponse(renderLiveBeaconPage(path.replace("/live/", "")));
      }

      return jsonResponse({ error: "Not Found" }, 404);
    } catch (err) {
      return jsonResponse({ error: "Internal Gateway Error", message: String(err?.message || err) }, 500);
    }
  },
};
