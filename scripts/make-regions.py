#!/usr/bin/env python3
"""행정동 경계 파일에서 날씨 지역 검색에 쓸 이름과 위치를 뽑는다.

사용법: scripts/make-regions.py HangJeongDong_ver날짜.geojson > Support/Regions.tsv
자료: https://github.com/vuski/admdongkor (CC BY 4.0), 원자료는 통계청 SGIS 행정동 경계(공공누리 제1유형)
"""
import json
import re
import sys
from collections import defaultdict


def area_and_center(ring):
    area = x = y = 0.0
    for (x1, y1, *_), (x2, y2, *_) in zip(ring, ring[1:]):
        cross = x1 * y2 - x2 * y1
        area += cross
        x += (x1 + x2) * cross
        y += (y1 + y2) * cross
    return abs(area / 2), (x / (3 * area), y / (3 * area))


def center(geometry):
    """섬이 많은 곳도 바다 한가운데가 되지 않도록 가장 넓은 땅의 가운데를 쓴다."""
    polygons = geometry["coordinates"] if geometry["type"] == "MultiPolygon" else [geometry["coordinates"]]
    return max((area_and_center(polygon[0]) for polygon in polygons), key=lambda item: item[0])[1]


def main(path):
    with open(path, encoding="utf-8") as file:
        features = json.load(file)["features"]
    towns, groups = {}, defaultdict(list)
    for feature in features:
        # "수원시장안구"처럼 붙은 이름을 나눈다.
        name = re.sub(r"(\S{2,}시)(\S+구)(?= )", r"\1 \2", feature["properties"]["adm_nm"])
        towns[name] = center(feature["geometry"])
        parts = name.split()
        for count in range(1, len(parts)):
            groups[" ".join(parts[:count])].append(towns[name])
    for name, points in groups.items():
        x, y = (sum(values) / len(points) for values in zip(*points))
        # 평균 위치는 바다일 수 있어 가장 가까운 읍면동의 위치를 쓴다.
        towns.setdefault(name, min(points, key=lambda p: (p[0] - x) ** 2 + (p[1] - y) ** 2))
    for name, (x, y) in sorted(towns.items()):
        # 날씨에는 약 1km 단위면 충분하고, 그보다 자세한 위치는 밖으로 보내지 않는다.
        print(f"{name}\t{y:.2f}\t{x:.2f}")


main(sys.argv[1])
