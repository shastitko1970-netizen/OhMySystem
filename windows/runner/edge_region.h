#pragma once
#include <windows.h>
#include <algorithm>
#include <cmath>
#include <vector>

// Match the hit region to the two concave shoulders and convex lower corners.
inline HRGN OmsEdge(int x, int w, int h, double scale, int lip) {
  if (h <= 0 || w <= 0) return nullptr;
  const double r = (std::min)({22.0*scale, h*.5, w*.5});
  const double a = (std::min)(static_cast<double>(lip), r);
  std::vector<POINT> pts(2*(h+1));
  for (int y=0; y<=h; ++y) {
    const double dy = (std::max)(0., y-h+r);
    const double inset = y<a ? std::sqrt(y*(2*a-y))-a : r-std::sqrt((std::max)(0.,r*r-dy*dy));
    const int dx=std::lround(inset);
    pts[y]={x+dx,y};
    pts[pts.size()-1-y]={x+w-dx,y};
  }
  return CreatePolygonRgn(pts.data(),static_cast<int>(pts.size()),WINDING);
}
