#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <filesystem>
#include <iostream>
#include <png.h>
#include <string>
#include <thread>
#include <vector>

namespace fs = std::filesystem;

struct Vec3 {
    double x, y, z;
    Vec3 operator+(const Vec3& o) const { return {x + o.x, y + o.y, z + o.z}; }
    Vec3 operator-(const Vec3& o) const { return {x - o.x, y - o.y, z - o.z}; }
    Vec3 operator*(double s) const { return {x * s, y * s, z * s}; }
};

static inline double clamp01(double v) { return std::max(0.0, std::min(1.0, v)); }
static inline double lerp(double a, double b, double t) { return a + (b - a) * t; }
static inline Vec3 lerp3(const Vec3& a, const Vec3& b, double t) {
    return {lerp(a.x, b.x, t), lerp(a.y, b.y, t), lerp(a.z, b.z, t)};
}
static inline double smooth(double t) { return t * t * (3.0 - 2.0 * t); }

static inline uint32_t hash4(int x, int y, int z, int w, uint32_t seed) {
    uint32_t h = seed;
    h ^= static_cast<uint32_t>(x) * 374761393u;
    h ^= static_cast<uint32_t>(y) * 668265263u;
    h ^= static_cast<uint32_t>(z) * 2147483647u;
    h ^= static_cast<uint32_t>(w) * 1597334677u;
    h = (h ^ (h >> 13)) * 1274126177u;
    return h ^ (h >> 16);
}

static inline double val4(int x, int y, int z, int w, uint32_t seed) {
    return static_cast<double>(hash4(x, y, z, w, seed) & 0xFFFFu) / 65535.0;
}

// Seamless 4D value noise evaluated on a 2D torus (cos/sin u, cos/sin v)
static double noise4d(double x, double y, double z, double w, uint32_t seed) {
    int ix = static_cast<int>(std::floor(x));
    int iy = static_cast<int>(std::floor(y));
    int iz = static_cast<int>(std::floor(z));
    int iw = static_cast<int>(std::floor(w));

    double fx = smooth(x - ix);
    double fy = smooth(y - iy);
    double fz = smooth(z - iz);
    double fw = smooth(w - iw);

    double acc = 0.0;
    for (int dw = 0; dw <= 1; ++dw) {
        double ww = dw ? fw : (1.0 - fw);
        for (int dz = 0; dz <= 1; ++dz) {
            double wz = ww * (dz ? fz : (1.0 - fz));
            for (int dy = 0; dy <= 1; ++dy) {
                double wy = wz * (dy ? fy : (1.0 - fy));
                for (int dx = 0; dx <= 1; ++dx) {
                    double wx = wy * (dx ? fx : (1.0 - fx));
                    acc += wx * val4(ix + dx, iy + dy, iz + dz, iw + dw, seed);
                }
            }
        }
    }
    return acc;
}

static double tileable_fbm(double u, double v, double radius, int octaves, uint32_t seed) {
    constexpr double TWO_PI = 6.28318530717958647692;
    double cx = std::cos(u * TWO_PI) * radius;
    double cy = std::sin(u * TWO_PI) * radius;
    double cz = std::cos(v * TWO_PI) * radius;
    double cw = std::sin(v * TWO_PI) * radius;

    double amp = 0.5;
    double freq = 1.0;
    double sum = 0.0;
    double norm = 0.0;
    for (int i = 0; i < octaves; ++i) {
        sum += amp * noise4d(cx * freq, cy * freq, cz * freq, cw * freq, seed + static_cast<uint32_t>(i * 97));
        norm += amp;
        amp *= 0.5;
        freq *= 2.03;
    }
    return sum / norm;
}

// Tileable 2D cellular Voronoi (periodic over [0,1) x [0,1))
static double tileable_voronoi(double u, double v, int cells, uint32_t seed) {
    double x = u * cells;
    double y = v * cells;
    int ix = static_cast<int>(std::floor(x));
    int iy = static_cast<int>(std::floor(y));
    double min_d = 9.0;
    for (int dy = -1; dy <= 1; ++dy) {
        for (int dx = -1; dx <= 1; ++dx) {
            int cx = ((ix + dx) % cells + cells) % cells;
            int cy = ((iy + dy) % cells + cells) % cells;
            uint32_t h1 = hash4(cx, cy, 11, 29, seed);
            uint32_t h2 = hash4(cx, cy, 43, 71, seed ^ 0x9e3779b9u);
            double px = (ix + dx) + static_cast<double>(h1 & 0xFFFFu) / 65535.0;
            double py = (iy + dy) + static_cast<double>(h2 & 0xFFFFu) / 65535.0;
            double d = std::hypot(px - x, py - y);
            min_d = std::min(min_d, d);
        }
    }
    return clamp01(min_d);
}

static bool write_png_rgb(const fs::path& path, int w, int h, const std::vector<uint8_t>& rgb) {
    FILE* fp = std::fopen(path.c_str(), "wb");
    if (!fp) return false;
    png_structp png = png_create_write_struct(PNG_LIBPNG_VER_STRING, nullptr, nullptr, nullptr);
    if (!png) { std::fclose(fp); return false; }
    png_infop info = png_create_info_struct(png);
    if (!info) { png_destroy_write_struct(&png, nullptr); std::fclose(fp); return false; }
    if (setjmp(png_jmpbuf(png))) {
        png_destroy_write_struct(&png, &info);
        std::fclose(fp);
        return false;
    }
    png_init_io(png, fp);
    png_set_compression_level(png, 6);
    png_set_IHDR(png, info, w, h, 8, PNG_COLOR_TYPE_RGB, PNG_INTERLACE_NONE,
                 PNG_COMPRESSION_TYPE_DEFAULT, PNG_FILTER_TYPE_DEFAULT);
    png_write_info(png, info);
    std::vector<png_bytep> rows(h);
    for (int y = 0; y < h; ++y) {
        rows[y] = const_cast<png_bytep>(&rgb[static_cast<size_t>(y) * w * 3]);
    }
    png_write_image(png, rows.data());
    png_write_end(png, nullptr);
    png_destroy_write_struct(&png, &info);
    std::fclose(fp);
    return true;
}

static void generate_normal_from_height(int sz, const std::vector<double>& hmap, double strength, std::vector<uint8_t>& out_rgb) {
    out_rgb.resize(static_cast<size_t>(sz) * sz * 3);
    auto sample = [&](int x, int y) {
        x = (x % sz + sz) % sz;
        y = (y % sz + sz) % sz;
        return hmap[static_cast<size_t>(y) * sz + x];
    };
    for (int y = 0; y < sz; ++y) {
        for (int x = 0; x < sz; ++x) {
            double tl = sample(x - 1, y - 1), t = sample(x, y - 1), tr = sample(x + 1, y - 1);
            double l  = sample(x - 1, y),                             r  = sample(x + 1, y);
            double bl = sample(x - 1, y + 1), b = sample(x, y + 1), br = sample(x + 1, y + 1);
            double dx = (tr + 2.0 * r + br) - (tl + 2.0 * l + bl);
            double dy = (bl + 2.0 * b + br) - (tl + 2.0 * t + tr);
            double nx = -dx * strength;
            double ny = -dy * strength;
            double nz = 1.0;
            double len = std::sqrt(nx * nx + ny * ny + nz * nz);
            nx /= len; ny /= len; nz /= len;
            size_t idx = (static_cast<size_t>(y) * sz + x) * 3;
            out_rgb[idx + 0] = static_cast<uint8_t>(clamp01(nx * 0.5 + 0.5) * 255.0);
            out_rgb[idx + 1] = static_cast<uint8_t>(clamp01(ny * 0.5 + 0.5) * 255.0);
            out_rgb[idx + 2] = static_cast<uint8_t>(clamp01(nz * 0.5 + 0.5) * 255.0);
        }
    }
}

struct TexSpec {
    std::string name;
    int size;
    double bump_strength;
};

static void synthesize_material(const TexSpec& spec, const fs::path& out_dir) {
    const int sz = spec.size;
    std::vector<uint8_t> albedo(static_cast<size_t>(sz) * sz * 3);
    std::vector<uint8_t> orm(static_cast<size_t>(sz) * sz * 3);
    std::vector<double> height(static_cast<size_t>(sz) * sz);
    std::vector<uint8_t> normal;

    constexpr double TWO_PI = 6.28318530717958647692;

    for (int y = 0; y < sz; ++y) {
        double v = static_cast<double>(y) / sz;
        for (int x = 0; x < sz; ++x) {
            double u = static_cast<double>(x) / sz;
            Vec3 col{0.8, 0.8, 0.8};
            double ao = 1.0;
            double rough = 0.7;
            double metal = 0.0;
            double h = 0.5;

            if (spec.name == "skin") {
                double macro = tileable_fbm(u, v, 1.8, 3, 101);
                double pore = tileable_voronoi(u, v, 28, 109);
                double micro = tileable_fbm(u, v, 8.0, 2, 113);
                double tint = 0.88 + macro * 0.10 + (1.0 - pore) * 0.05;
                col = {tint, tint * 0.96, tint * 0.94};
                h = 0.5 + (1.0 - pore) * 0.12 + micro * 0.08;
                ao = 0.92 + pore * 0.08;
                rough = clamp01(0.48 + macro * 0.14 + (1.0 - pore) * 0.06);
                metal = 0.0;
            } else if (spec.name == "cloth_cotton") {
                double warp = std::sin(u * 64.0 * TWO_PI) * 0.5 + 0.5;
                double weft = std::sin(v * 64.0 * TWO_PI) * 0.5 + 0.5;
                double weave = 0.5 * warp + 0.5 * weft;
                double fold = tileable_fbm(u, v, 1.6, 4, 201);
                double shade = 0.78 + weave * 0.14 + fold * 0.14;
                col = {shade, shade, shade};
                h = weave * 0.45 + fold * 0.55;
                ao = 0.84 + weave * 0.16;
                rough = clamp01(0.80 + (1.0 - weave) * 0.14);
            } else if (spec.name == "cloth_denim") {
                double twill = std::sin((u * 48.0 + v * 48.0) * TWO_PI) * 0.5 + 0.5;
                double cross = std::sin((u * 48.0 - v * 48.0) * TWO_PI) * 0.5 + 0.5;
                double worn = tileable_fbm(u, v, 2.2, 4, 211);
                double shade = 0.74 + twill * 0.16 + worn * 0.16;
                col = {shade * 0.95, shade * 0.97, shade};
                h = twill * 0.6 + cross * 0.2 + worn * 0.2;
                ao = 0.80 + twill * 0.20;
                rough = clamp01(0.82 + worn * 0.12);
            } else if (spec.name == "cloth_suit") {
                double weave = (std::sin(u * 76.0 * TWO_PI) * std::sin(v * 76.0 * TWO_PI)) * 0.5 + 0.5;
                double f = tileable_fbm(u, v, 2.0, 3, 223);
                double shade = 0.80 + weave * 0.10 + f * 0.10;
                col = {shade, shade, shade};
                h = weave * 0.35 + f * 0.65;
                ao = 0.88 + weave * 0.12;
                rough = clamp01(0.70 + weave * 0.12);
            } else if (spec.name == "leather") {
                double cell = tileable_voronoi(u, v, 22, 307);
                double crease = tileable_fbm(u, v, 2.5, 4, 311);
                double shade = 0.74 + (1.0 - cell) * 0.16 + crease * 0.14;
                col = {shade, shade * 0.97, shade * 0.94};
                h = (1.0 - cell) * 0.65 + crease * 0.35;
                ao = 0.76 + (1.0 - cell) * 0.24;
                rough = clamp01(0.38 + cell * 0.26 + crease * 0.12);
            } else if (spec.name == "hair") {
                double strand = tileable_fbm(u * 4.0, v * 0.35, 3.0, 4, 401);
                double fine = std::sin(u * 90.0 * TWO_PI + strand * 4.0) * 0.5 + 0.5;
                double shade = 0.68 + strand * 0.22 + fine * 0.15;
                col = {shade, shade * 0.98, shade * 0.95};
                h = fine * 0.6 + strand * 0.4;
                ao = 0.75 + fine * 0.25;
                rough = clamp01(0.34 + (1.0 - fine) * 0.24);
            } else if (spec.name == "eye") {
                double d = std::hypot(u - 0.5, v - 0.5);
                double radial = tileable_fbm(std::atan2(v - 0.5, u - 0.5) / TWO_PI + 0.5, d * 2.0, 2.0, 3, 419);
                col = lerp3({0.18, 0.24, 0.30}, {0.82, 0.80, 0.78}, clamp01((d - 0.22) * 5.0));
                if (d < 0.14) col = {0.04, 0.04, 0.05};
                else if (d < 0.26) col = col * (0.75 + radial * 0.4);
                h = 0.5 + (d < 0.26 ? 0.15 : 0.0);
                rough = 0.12;
            } else if (spec.name == "gunmetal") {
                double brush = tileable_fbm(u * 0.35, v * 3.5, 3.2, 4, 503);
                double scratch = tileable_fbm(u * 1.2, v * 6.0, 4.0, 3, 509);
                double shade = 0.70 + brush * 0.20 + scratch * 0.12;
                col = {shade * 0.96, shade * 0.98, shade};
                h = brush * 0.65 + scratch * 0.35;
                ao = 0.84 + brush * 0.16;
                rough = clamp01(0.28 + brush * 0.18);
                metal = 0.88;
            } else if (spec.name == "blued_steel") {
                double brush = tileable_fbm(u * 0.4, v * 3.2, 3.0, 4, 521);
                double shade = 0.66 + brush * 0.22;
                col = {shade * 0.90, shade * 0.94, shade};
                h = brush;
                ao = 0.82 + brush * 0.18;
                rough = clamp01(0.24 + brush * 0.16);
                metal = 0.90;
            } else if (spec.name == "chrome") {
                double lathe = std::sin(v * 64.0 * TWO_PI) * 0.5 + 0.5;
                double f = tileable_fbm(u, v * 2.0, 2.2, 3, 541);
                double shade = 0.82 + lathe * 0.08 + f * 0.10;
                col = {shade, shade, shade};
                h = lathe * 0.4 + f * 0.6;
                ao = 0.90 + lathe * 0.10;
                rough = clamp01(0.14 + f * 0.10);
                metal = 0.96;
            } else if (spec.name == "walnut") {
                double warp = tileable_fbm(u, v, 1.8, 3, 601) * 4.5;
                double ring = std::sin((u * 12.0 + warp) * TWO_PI) * 0.5 + 0.5;
                double pore = tileable_fbm(u * 2.8, v * 0.4, 3.0, 4, 607);
                col = lerp3({0.46, 0.27, 0.16}, {0.82, 0.54, 0.34}, clamp01(ring * 0.65 + pore * 0.35));
                h = ring * 0.5 + pore * 0.5;
                ao = 0.80 + ring * 0.20;
                rough = clamp01(0.42 + (1.0 - ring) * 0.24);
            } else if (spec.name == "polymer") {
                double stipple = tileable_voronoi(u, v, 36, 631);
                double n = tileable_fbm(u, v, 2.0, 3, 641);
                double shade = 0.68 + (1.0 - stipple) * 0.20 + n * 0.10;
                col = {shade, shade, shade};
                h = 1.0 - stipple * 0.85;
                ao = 0.72 + (1.0 - stipple) * 0.28;
                rough = clamp01(0.58 + stipple * 0.24);
            } else if (spec.name == "brass") {
                double f = tileable_fbm(u, v, 2.2, 3, 653);
                double shade = 0.82 + f * 0.16;
                col = {0.92 * shade, 0.72 * shade, 0.30 * shade};
                h = f;
                rough = clamp01(0.18 + f * 0.12);
                metal = 0.94;
            } else if (spec.name == "stucco") {
                double plaster = tileable_fbm(u, v, 3.0, 5, 701);
                double grit = tileable_voronoi(u, v, 24, 709);
                double shade = 0.76 + plaster * 0.18 + grit * 0.08;
                col = {shade, shade * 0.99, shade * 0.96};
                h = plaster * 0.75 + grit * 0.25;
                ao = 0.82 + plaster * 0.18;
                rough = clamp01(0.84 + grit * 0.10);
            } else if (spec.name == "brick") {
                int rows = 8, cols = 4;
                double ry = v * rows;
                int row = static_cast<int>(std::floor(ry));
                double gy = ry - row;
                double rx = u * cols + (row % 2 ? 0.5 : 0.0);
                int col_i = static_cast<int>(std::floor(rx));
                double gx = rx - col_i;
                bool mortar = (gy < 0.10 || gy > 0.90 || gx < 0.06 || gx > 0.94);
                double grain = tileable_fbm(u, v, 3.2, 4, 733);
                double var = static_cast<double>(hash4(col_i % cols, row % rows, 7, 13, 739) & 0xFFu) / 255.0;
                if (mortar) {
                    col = {0.58 + grain * 0.12, 0.57 + grain * 0.12, 0.55 + grain * 0.12};
                    h = 0.18 + grain * 0.12;
                    ao = 0.65;
                    rough = 0.95;
                } else {
                    double b = 0.68 + var * 0.22 + grain * 0.14;
                    col = {b, b * 0.90, b * 0.86};
                    h = 0.65 + grain * 0.30;
                    ao = 0.88 + grain * 0.12;
                    rough = 0.88;
                }
            } else if (spec.name == "concrete") {
                double n1 = tileable_fbm(u, v, 2.8, 5, 751);
                double pit = tileable_voronoi(u, v, 20, 757);
                bool seam = (std::fmod(v * 2.0, 1.0) < 0.025) || (std::fmod(u * 2.0, 1.0) < 0.02);
                double shade = 0.72 + n1 * 0.20 + (seam ? -0.16 : 0.0);
                col = {shade, shade, shade};
                h = n1 * 0.7 + pit * 0.2 + (seam ? -0.25 : 0.0);
                ao = seam ? 0.62 : (0.82 + n1 * 0.18);
                rough = 0.90;
            } else if (spec.name == "shingle") {
                int rows = 10, cols = 6;
                double ry = v * rows;
                int row = static_cast<int>(std::floor(ry));
                double gy = ry - row;
                double rx = u * cols + (row % 2 ? 0.5 : 0.0);
                int col_i = static_cast<int>(std::floor(rx));
                double gx = rx - col_i;
                double grit = tileable_fbm(u, v, 4.0, 4, 809);
                double tile_var = static_cast<double>(hash4(col_i % cols, row % rows, 3, 5, 811) & 0xFFu) / 255.0;
                bool gap = (gy < 0.09 || gx < 0.04);
                double shade = gap ? 0.42 : (0.68 + tile_var * 0.18 + grit * 0.16 - gy * 0.12);
                col = {shade, shade, shade};
                h = gap ? 0.12 : (0.45 + (1.0 - gy) * 0.40 + grit * 0.15);
                ao = gap ? 0.55 : (0.80 + (1.0 - gy) * 0.20);
                rough = 0.88;
            } else if (spec.name == "timber") {
                double plank_y = std::fmod(v * 6.0, 1.0);
                bool seam = plank_y < 0.04;
                double grain = tileable_fbm(u * 0.4, v * 3.5, 3.0, 4, 853);
                double shade = seam ? 0.38 : (0.68 + grain * 0.26);
                col = {shade, shade * 0.92, shade * 0.85};
                h = seam ? 0.15 : (0.55 + grain * 0.40);
                ao = seam ? 0.60 : (0.84 + grain * 0.16);
                rough = 0.84;
            } else if (spec.name == "glass") {
                double grad = 0.72 + 0.18 * (1.0 - v);
                double streak = tileable_fbm(u, v, 2.0, 2, 907);
                col = {0.22 * grad + streak * 0.05, 0.32 * grad + streak * 0.06, 0.42 * grad + streak * 0.08};
                h = 0.5 + streak * 0.02;
                rough = 0.08;
                metal = 0.35;
            }

            size_t idx = (static_cast<size_t>(y) * sz + x) * 3;
            albedo[idx + 0] = static_cast<uint8_t>(clamp01(col.x) * 255.0);
            albedo[idx + 1] = static_cast<uint8_t>(clamp01(col.y) * 255.0);
            albedo[idx + 2] = static_cast<uint8_t>(clamp01(col.z) * 255.0);

            orm[idx + 0] = static_cast<uint8_t>(clamp01(ao) * 255.0);
            orm[idx + 1] = static_cast<uint8_t>(clamp01(rough) * 255.0);
            orm[idx + 2] = static_cast<uint8_t>(clamp01(metal) * 255.0);

            height[static_cast<size_t>(y) * sz + x] = h;
        }
    }

    generate_normal_from_height(sz, height, spec.bump_strength, normal);

    write_png_rgb(out_dir / (spec.name + "_albedo.png"), sz, sz, albedo);
    write_png_rgb(out_dir / (spec.name + "_orm.png"), sz, sz, orm);
    write_png_rgb(out_dir / (spec.name + "_normal.png"), sz, sz, normal);
}

int main(int argc, char** argv) {
    fs::path out_dir = argc > 1 ? fs::path(argv[1]) : fs::path("pbr_textures");
    fs::create_directories(out_dir);

    std::vector<TexSpec> specs = {
        {"skin", 256, 1.4},
        {"cloth_cotton", 256, 2.2},
        {"cloth_denim", 256, 2.6},
        {"cloth_suit", 256, 1.8},
        {"leather", 256, 3.0},
        {"hair", 256, 2.6},
        {"eye", 128, 0.8},
        {"gunmetal", 256, 2.2},
        {"blued_steel", 256, 2.0},
        {"chrome", 256, 1.4},
        {"walnut", 256, 2.4},
        {"polymer", 256, 3.2},
        {"brass", 128, 1.2},
        {"stucco", 256, 2.8},
        {"brick", 256, 4.2},
        {"concrete", 256, 3.0},
        {"shingle", 256, 4.0},
        {"timber", 256, 3.2},
        {"glass", 128, 0.4},
    };

    unsigned int nthreads = std::max(2u, std::min(8u, std::thread::hardware_concurrency()));
    std::vector<std::thread> pool;
    std::atomic<size_t> next_idx{0};

    for (unsigned int t = 0; t < nthreads; ++t) {
        pool.emplace_back([&]() {
            while (true) {
                size_t i = next_idx.fetch_add(1);
                if (i >= specs.size()) break;
                synthesize_material(specs[i], out_dir);
            }
        });
    }
    for (auto& th : pool) th.join();

    std::cout << "[C++ PBR TexGen] Synthesized " << specs.size()
              << " PBR texture sets (" << specs.size() * 3 << " PNG maps) into "
              << out_dir << " using " << nthreads << " threads.\n";
    return 0;
}
