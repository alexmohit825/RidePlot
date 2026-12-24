import Foundation

enum SampleRoutes {
    static func curatedStarterRoutes() -> [SavedRoute] {
        [
            palouseGravelLoop(),
            issaquahAlpsClimb(),
            lakeSammamishQuiet(),
        ]
    }

    static func palouseGravelLoop() -> SavedRoute {
        // Real Palouse rolling wheat hills corridor near Colfax / Steptoe Butte, WA
        let rawCoords: [(Double, Double, Double)] = [
            (46.8802, -117.3642, 602),
            (46.8920, -117.3520, 628),
            (46.9065, -117.3385, 675),
            (46.9210, -117.3260, 742),
            (46.9355, -117.3140, 818),
            (46.9490, -117.3025, 892),
            (46.9615, -117.2960, 948),
            (46.9720, -117.3080, 886),
            (46.9685, -117.3320, 812),
            (46.9560, -117.3540, 764),
            (46.9410, -117.3690, 725),
            (46.9245, -117.3765, 688),
            (46.9080, -117.3740, 650),
            (46.8935, -117.3695, 620),
            (46.8802, -117.3642, 602),
        ]

        let totalDist = 39590.0 // 24.6 mi
        let stepDist = totalDist / Double(rawCoords.count - 1)
        var geom: [RoutePoint] = []
        var elev: [ElevationSample] = []

        for (i, pt) in rawCoords.enumerated() {
            let d = Double(i) * stepDist
            let grade: Double
            if i == 0 {
                grade = 0
            } else {
                let dEle = pt.2 - rawCoords[i - 1].2
                grade = max(-14, min(14, (dEle / stepDist) * 100.0))
            }
            geom.append(RoutePoint(lat: pt.0, lon: pt.1, cumDist: d))
            elev.append(ElevationSample(lat: pt.0, lon: pt.1, ele: pt.2, cumDist: d, gradePct: (grade * 10).rounded() / 10))
        }

        let climbs: [ClimbSegment] = [
            ClimbSegment(
                id: "palouse-climb-1",
                name: "Steptoe Ridge Ascent (Cat 3)",
                category: "Cat 3",
                startDistMeters: 5650,
                endDistMeters: 16960,
                lengthMeters: 11310,
                elevationGainMeters: 320,
                avgGradePct: 5.4,
                maxGradePct: 9.8,
                climbScore: 162,
                startLat: 46.9065,
                startLon: -117.3385,
                summitLat: 46.9615,
                summitLon: -117.2960,
                profileSlices: [
                    ClimbProfileSlice(startDistMeters: 5650, endDistMeters: 7900, elevationMeters: 675, gradePct: 3.6),
                    ClimbProfileSlice(startDistMeters: 7900, endDistMeters: 10150, elevationMeters: 742, gradePct: 5.2),
                    ClimbProfileSlice(startDistMeters: 10150, endDistMeters: 12400, elevationMeters: 818, gradePct: 6.8),
                    ClimbProfileSlice(startDistMeters: 12400, endDistMeters: 14680, elevationMeters: 892, gradePct: 8.1),
                    ClimbProfileSlice(startDistMeters: 14680, endDistMeters: 16960, elevationMeters: 948, gradePct: 9.4),
                ]
            ),
        ]

        let cues: [NavigationCue] = [
            NavigationCue(id: "p-cue-1", index: 0, distanceFromStartMeters: 0, instruction: "Head northeast on Palouse Scenic Byway", verbalInstruction: "Head northeast on Palouse Scenic Byway", streetNames: ["Palouse Scenic Byway"], maneuverType: 1, lat: 46.8802, lon: -117.3642, isCustom: false),
            NavigationCue(id: "p-cue-2", index: 2, distanceFromStartMeters: 5650, instruction: "Turn right onto Steptoe Gravel Ridge Rd", verbalInstruction: "Turn right onto Steptoe Gravel Ridge Road", streetNames: ["Steptoe Gravel Ridge Rd"], maneuverType: 10, lat: 46.9065, lon: -117.3385, isCustom: false),
            NavigationCue(id: "p-cue-3", index: 6, distanceFromStartMeters: 16960, instruction: "Water & scenic overlook at Steptoe Summit", verbalInstruction: "Water and scenic overlook ahead at Steptoe Summit", streetNames: nil, maneuverType: 0, lat: 46.9615, lon: -117.2960, isCustom: true),
            NavigationCue(id: "p-cue-4", index: 8, distanceFromStartMeters: 22620, instruction: "Bear left onto Wheatfield Valley Descent", verbalInstruction: "Bear left onto Wheatfield Valley Descent", streetNames: ["Wheatfield Valley Rd"], maneuverType: 15, lat: 46.9685, lon: -117.3320, isCustom: false),
            NavigationCue(id: "p-cue-5", index: 14, distanceFromStartMeters: 39590, instruction: "Arrive back at Start", verbalInstruction: "You have arrived at your destination", streetNames: nil, maneuverType: 4, lat: 46.8802, lon: -117.3642, isCustom: false),
        ]

        let weather = WeatherTimeline(
            samples: [
                WeatherSample(distanceMeters: 0, lat: 46.8802, lon: -117.3642, etaISO: "", legBearingDeg: 35, windSpeedMph: 8.5, windFromDeg: 220, windEffect: "tailwind", tempF: 64, precipProbPct: 5, weatherCode: 1),
                WeatherSample(distanceMeters: 13200, lat: 46.9355, lon: -117.3140, etaISO: "", legBearingDeg: 32, windSpeedMph: 10.2, windFromDeg: 225, windEffect: "tailwind", tempF: 66, precipProbPct: 10, weatherCode: 1),
                WeatherSample(distanceMeters: 26400, lat: 46.9560, lon: -117.3540, etaISO: "", legBearingDeg: 210, windSpeedMph: 11.0, windFromDeg: 230, windEffect: "headwind", tempF: 68, precipProbPct: 10, weatherCode: 2),
                WeatherSample(distanceMeters: 39590, lat: 46.8802, lon: -117.3642, etaISO: "", legBearingDeg: 185, windSpeedMph: 9.4, windFromDeg: 240, windEffect: "crosswind", tempF: 69, precipProbPct: 5, weatherCode: 1),
            ],
            summary: WeatherSummary(headwindPct: 25, tailwindPct: 50, crosswindPct: 25, maxWindMph: 11.0, maxRainProb: 10)
        )

        return SavedRoute(
            id: UUID(uuidString: "11111111-2222-3333-4444-555555555501")!,
            name: "Palouse Golden Hills Gravel Loop",
            createdAt: Date(),
            profile: .gravel,
            distanceMeters: totalDist,
            estimatedDurationSeconds: 6180,
            elevationGainMeters: 561,
            elevationLossMeters: 561,
            trafficStressScore: 1.35,
            waypoints: [
                RouteWaypoint(lat: 46.8802, lon: -117.3642, name: "Start / Finish"),
                RouteWaypoint(lat: 46.9615, lon: -117.2960, name: "Steptoe Ridge Summit"),
            ],
            geometry: geom,
            elevationProfile: elev,
            surfaceBreakdown: [
                BreakdownSlice(type: "gravel", distanceMeters: 22962, percentage: 58.0),
                BreakdownSlice(type: "paved", distanceMeters: 14648, percentage: 37.0),
                BreakdownSlice(type: "dirt", distanceMeters: 1980, percentage: 5.0),
            ],
            waytypeBreakdown: [
                BreakdownSlice(type: "quiet_road", distanceMeters: 21378, percentage: 54.0),
                BreakdownSlice(type: "track", distanceMeters: 15836, percentage: 40.0),
                BreakdownSlice(type: "cycleway", distanceMeters: 2376, percentage: 6.0),
            ],
            climbs: climbs,
            cues: cues,
            weather: weather,
            offlineCorridorCached: false
        )
    }

    static func issaquahAlpsClimb() -> SavedRoute {
        let rawCoords: [(Double, Double, Double)] = [
            (47.5301, -122.0326, 36),
            (47.5345, -122.0490, 92),
            (47.5382, -122.0675, 198),
            (47.5418, -122.0880, 326),
            (47.5375, -122.1045, 428),
            (47.5260, -122.0990, 340),
            (47.5190, -122.0780, 214),
            (47.5225, -122.0540, 108),
            (47.5301, -122.0326, 36),
        ]

        let totalDist = 29290.0 // 18.2 mi
        let stepDist = totalDist / Double(rawCoords.count - 1)
        var geom: [RoutePoint] = []
        var elev: [ElevationSample] = []

        for (i, pt) in rawCoords.enumerated() {
            let d = Double(i) * stepDist
            let grade = i == 0 ? 0.0 : max(-15, min(15, ((pt.2 - rawCoords[i - 1].2) / stepDist) * 100.0))
            geom.append(RoutePoint(lat: pt.0, lon: pt.1, cumDist: d))
            elev.append(ElevationSample(lat: pt.0, lon: pt.1, ele: pt.2, cumDist: d, gradePct: (grade * 10).rounded() / 10))
        }

        let climbs = [
            ClimbSegment(
                id: "issaquah-climb-1",
                name: "Cougar Mountain Summit (Cat 2)",
                category: "Cat 2",
                startDistMeters: 3660,
                endDistMeters: 14645,
                lengthMeters: 10985,
                elevationGainMeters: 392,
                avgGradePct: 6.4,
                maxGradePct: 11.2,
                climbScore: 245,
                startLat: 47.5345,
                startLon: -122.0490,
                summitLat: 47.5375,
                summitLon: -122.1045,
                profileSlices: [
                    ClimbProfileSlice(startDistMeters: 3660, endDistMeters: 6400, elevationMeters: 198, gradePct: 4.8),
                    ClimbProfileSlice(startDistMeters: 6400, endDistMeters: 9150, elevationMeters: 280, gradePct: 6.5),
                    ClimbProfileSlice(startDistMeters: 9150, endDistMeters: 11900, elevationMeters: 365, gradePct: 8.6),
                    ClimbProfileSlice(startDistMeters: 11900, endDistMeters: 14645, elevationMeters: 428, gradePct: 10.4),
                ]
            ),
        ]

        let cues = [
            NavigationCue(id: "i-cue-1", index: 0, distanceFromStartMeters: 0, instruction: "Depart Issaquah Depot heading west", verbalInstruction: "Depart Issaquah Depot heading west", streetNames: ["Sunset Way"], maneuverType: 1, lat: 47.5301, lon: -122.0326, isCustom: false),
            NavigationCue(id: "i-cue-2", index: 4, distanceFromStartMeters: 14645, instruction: "Summit of Cougar Mountain — regroup & descend carefully", verbalInstruction: "Summit of Cougar Mountain ahead, descend carefully", streetNames: nil, maneuverType: 0, lat: 47.5375, lon: -122.1045, isCustom: true),
            NavigationCue(id: "i-cue-3", index: 8, distanceFromStartMeters: 29290, instruction: "Arrive back at Issaquah Depot", verbalInstruction: "You have arrived at Issaquah Depot", streetNames: nil, maneuverType: 4, lat: 47.5301, lon: -122.0326, isCustom: false),
        ]

        let weather = WeatherTimeline(
            samples: [
                WeatherSample(distanceMeters: 0, lat: 47.5301, lon: -122.0326, etaISO: "", legBearingDeg: 280, windSpeedMph: 7.0, windFromDeg: 205, windEffect: "crosswind", tempF: 57, precipProbPct: 20, weatherCode: 2),
                WeatherSample(distanceMeters: 14645, lat: 47.5375, lon: -122.1045, etaISO: "", legBearingDeg: 245, windSpeedMph: 11.5, windFromDeg: 215, windEffect: "headwind", tempF: 52, precipProbPct: 25, weatherCode: 3),
                WeatherSample(distanceMeters: 29290, lat: 47.5301, lon: -122.0326, etaISO: "", legBearingDeg: 75, windSpeedMph: 8.0, windFromDeg: 210, windEffect: "tailwind", tempF: 58, precipProbPct: 15, weatherCode: 2),
            ],
            summary: WeatherSummary(headwindPct: 33, tailwindPct: 33, crosswindPct: 34, maxWindMph: 11.5, maxRainProb: 25)
        )

        return SavedRoute(
            id: UUID(uuidString: "11111111-2222-3333-4444-555555555502")!,
            name: "Issaquah Alps Climb Challenge",
            createdAt: Date().addingTimeInterval(-3600),
            profile: .road,
            distanceMeters: totalDist,
            estimatedDurationSeconds: 5040,
            elevationGainMeters: 735,
            elevationLossMeters: 735,
            trafficStressScore: 2.05,
            waypoints: [
                RouteWaypoint(lat: 47.5301, lon: -122.0326, name: "Issaquah Depot"),
                RouteWaypoint(lat: 47.5375, lon: -122.1045, name: "Cougar Mountain"),
            ],
            geometry: geom,
            elevationProfile: elev,
            surfaceBreakdown: [
                BreakdownSlice(type: "paved", distanceMeters: 27825, percentage: 95.0),
                BreakdownSlice(type: "paved_rough", distanceMeters: 1465, percentage: 5.0),
            ],
            waytypeBreakdown: [
                BreakdownSlice(type: "quiet_road", distanceMeters: 19038, percentage: 65.0),
                BreakdownSlice(type: "main_road", distanceMeters: 7322, percentage: 25.0),
                BreakdownSlice(type: "cycleway", distanceMeters: 2930, percentage: 10.0),
            ],
            climbs: climbs,
            cues: cues,
            weather: weather,
            offlineCorridorCached: false
        )
    }

    static func lakeSammamishQuiet() -> SavedRoute {
        let rawCoords: [(Double, Double, Double)] = [
            (47.5580, -122.0620, 14),
            (47.5790, -122.0695, 16),
            (47.6020, -122.0785, 18),
            (47.6240, -122.0890, 15),
            (47.6480, -122.1050, 14),
            (47.6695, -122.1210, 15),
        ]

        let totalDist = 23818.0 // 14.8 mi
        let stepDist = totalDist / Double(rawCoords.count - 1)
        var geom: [RoutePoint] = []
        var elev: [ElevationSample] = []

        for (i, pt) in rawCoords.enumerated() {
            let d = Double(i) * stepDist
            geom.append(RoutePoint(lat: pt.0, lon: pt.1, cumDist: d))
            elev.append(ElevationSample(lat: pt.0, lon: pt.1, ele: pt.2, cumDist: d, gradePct: 0.4))
        }

        let cues = [
            NavigationCue(id: "s-cue-1", index: 0, distanceFromStartMeters: 0, instruction: "Start north on East Lake Sammamish Trail", verbalInstruction: "Start north on East Lake Sammamish Trail", streetNames: ["East Lake Sammamish Trail"], maneuverType: 1, lat: 47.5580, lon: -122.0620, isCustom: false),
            NavigationCue(id: "s-cue-2", index: 3, distanceFromStartMeters: 14290, instruction: "Coffee & water fountain at Sammamish Landing", verbalInstruction: "Coffee and water fountain ahead at Sammamish Landing", streetNames: nil, maneuverType: 0, lat: 47.6240, lon: -122.0890, isCustom: true),
            NavigationCue(id: "s-cue-3", index: 5, distanceFromStartMeters: 23818, instruction: "Arrive at Marymoor Park Velodrome", verbalInstruction: "Arrive at Marymoor Park Velodrome", streetNames: nil, maneuverType: 4, lat: 47.6695, lon: -122.1210, isCustom: false),
        ]

        let weather = WeatherTimeline(
            samples: [
                WeatherSample(distanceMeters: 0, lat: 47.5580, lon: -122.0620, etaISO: "", legBearingDeg: 340, windSpeedMph: 6.0, windFromDeg: 170, windEffect: "tailwind", tempF: 61, precipProbPct: 10, weatherCode: 1),
                WeatherSample(distanceMeters: 23818, lat: 47.6695, lon: -122.1210, etaISO: "", legBearingDeg: 335, windSpeedMph: 6.8, windFromDeg: 175, windEffect: "tailwind", tempF: 62, precipProbPct: 10, weatherCode: 1),
            ],
            summary: WeatherSummary(headwindPct: 0, tailwindPct: 100, crosswindPct: 0, maxWindMph: 6.8, maxRainProb: 10)
        )

        return SavedRoute(
            id: UUID(uuidString: "11111111-2222-3333-4444-555555555503")!,
            name: "Lake Sammamish Quiet Bikeway",
            createdAt: Date().addingTimeInterval(-7200),
            profile: .quiet,
            distanceMeters: totalDist,
            estimatedDurationSeconds: 3660,
            elevationGainMeters: 128,
            elevationLossMeters: 126,
            trafficStressScore: 1.08,
            waypoints: [
                RouteWaypoint(lat: 47.5580, lon: -122.0620, name: "Lake Sammamish State Park"),
                RouteWaypoint(lat: 47.6695, lon: -122.1210, name: "Marymoor Velodrome"),
            ],
            geometry: geom,
            elevationProfile: elev,
            surfaceBreakdown: [
                BreakdownSlice(type: "paved", distanceMeters: 22627, percentage: 95.0),
                BreakdownSlice(type: "gravel", distanceMeters: 1191, percentage: 5.0),
            ],
            waytypeBreakdown: [
                BreakdownSlice(type: "cycleway", distanceMeters: 20483, percentage: 86.0),
                BreakdownSlice(type: "quiet_road", distanceMeters: 3335, percentage: 14.0),
            ],
            climbs: [],
            cues: cues,
            weather: weather,
            offlineCorridorCached: false
        )
    }
}
