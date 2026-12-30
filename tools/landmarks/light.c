// Skylight on the vertices of a model, by tracing diffuse paths on the processor.
// Every ray that leaves upward finds an even sky. One that leaves downward finds
// the ground around the model, which the sun and sky light. The same tree tells
// how far a simplified form lies from the full one.
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef struct { float lo[3], hi[3]; int32_t a, n; } Node;   // n > 0: leaf over faces a … a + n, else the children a and a + 1
typedef struct { float p[3], u[3], v[3], n[3]; } Face;
typedef struct { Node *nodes; Face *faces; int count; } Scene;

static void bounds(const Face *f, int n, float *lo, float *hi) {
    for (int k = 0; k < 3; k++) lo[k] = 1e30f, hi[k] = -1e30f;
    for (int i = 0; i < n; i++)
        for (int k = 0; k < 3; k++) {
            float a = f[i].p[k], b = a + f[i].u[k], c = a + f[i].v[k];
            lo[k] = fminf(lo[k], fminf(a, fminf(b, c)));
            hi[k] = fmaxf(hi[k], fmaxf(a, fmaxf(b, c)));
        }
}

static float middle(const Face *f, int k) { return f->p[k] + (f->u[k] + f->v[k]) / 3; }

static void split(Scene *s, int at, int first, int n) {
    Node *node = &s->nodes[at];
    bounds(s->faces + first, n, node->lo, node->hi);
    if (n <= 4) { node->a = first, node->n = n; return; }
    int axis = 0;
    float lo[3] = {1e30f, 1e30f, 1e30f}, hi[3] = {-1e30f, -1e30f, -1e30f};
    for (int i = first; i < first + n; i++)
        for (int k = 0; k < 3; k++) { float m = middle(s->faces + i, k); lo[k] = fminf(lo[k], m); hi[k] = fmaxf(hi[k], m); }
    for (int k = 1; k < 3; k++) if (hi[k] - lo[k] > hi[axis] - lo[axis]) axis = k;
    float cut = 0.5f * (lo[axis] + hi[axis]);
    int i = first, j = first + n - 1;
    while (i <= j) {
        if (middle(s->faces + i, axis) < cut) i++;
        else { Face t = s->faces[i]; s->faces[i] = s->faces[j]; s->faces[j] = t; j--; }
    }
    int left = i - first;
    if (left == 0 || left == n) left = n / 2;
    int kids = s->count;
    s->count += 2;
    node->a = kids, node->n = 0;
    split(s, kids, first, left);
    split(s, kids + 1, first + left, n - left);
}

Scene *scene(const float *points, const int32_t *index, int n) {
    Scene *s = malloc(sizeof *s);
    s->faces = malloc(sizeof(Face) * (size_t)(n > 0 ? n : 1));
    s->nodes = malloc(sizeof(Node) * (size_t)(2 * n + 2));
    for (int i = 0; i < n; i++) {
        Face *f = s->faces + i;
        const float *a = points + 3 * index[3 * i], *b = points + 3 * index[3 * i + 1], *c = points + 3 * index[3 * i + 2];
        for (int k = 0; k < 3; k++) f->p[k] = a[k], f->u[k] = b[k] - a[k], f->v[k] = c[k] - a[k];
        f->n[0] = f->u[1] * f->v[2] - f->u[2] * f->v[1];
        f->n[1] = f->u[2] * f->v[0] - f->u[0] * f->v[2];
        f->n[2] = f->u[0] * f->v[1] - f->u[1] * f->v[0];
    }
    s->count = 1;
    split(s, 0, 0, n);
    return s;
}

void drop(Scene *s) { free(s->nodes); free(s->faces); free(s); }

static const Face *trace(const Scene *s, const float *o, const float *d, float *reach) {
    float inv[3] = {1 / d[0], 1 / d[1], 1 / d[2]};
    const Face *hit = 0;
    int stack[64], top = 0;
    stack[top++] = 0;
    while (top) {
        const Node *node = s->nodes + stack[--top];
        float near = 0, far = *reach;
        for (int k = 0; k < 3; k++) {
            float a = (node->lo[k] - o[k]) * inv[k], b = (node->hi[k] - o[k]) * inv[k];
            near = fmaxf(near, fminf(a, b));
            far = fminf(far, fmaxf(a, b));
        }
        if (near > far) continue;
        if (node->n == 0) { stack[top++] = node->a; stack[top++] = node->a + 1; continue; }
        for (int i = node->a; i < node->a + node->n; i++) {
            const Face *f = s->faces + i;
            float det = -(d[0] * f->n[0] + d[1] * f->n[1] + d[2] * f->n[2]);
            if (fabsf(det) < 1e-14f) continue;
            float w[3] = {o[0] - f->p[0], o[1] - f->p[1], o[2] - f->p[2]};
            float t = (w[0] * f->n[0] + w[1] * f->n[1] + w[2] * f->n[2]) / det;
            if (t <= 1e-4f || t >= *reach) continue;
            float q[3] = {w[1] * d[2] - w[2] * d[1], w[2] * d[0] - w[0] * d[2], w[0] * d[1] - w[1] * d[0]};
            float u = (f->v[0] * q[0] + f->v[1] * q[1] + f->v[2] * q[2]) / det;
            float v = -(f->u[0] * q[0] + f->u[1] * q[1] + f->u[2] * q[2]) / det;
            if (u < 0 || v < 0 || u + v > 1) continue;
            *reach = t;
            hit = f;
        }
    }
    return hit;
}

static float next(uint32_t *seed) {
    *seed = *seed * 1664525u + 1013904223u;
    uint32_t x = *seed;
    x = (x ^ (x >> 16)) * 0x7feb352du;
    x = (x ^ (x >> 15)) * 0x846ca68bu;
    return ((x ^ (x >> 16)) >> 8) * (1.f / 16777216.f);
}

static void scatter(const float *n, float a, float b, float *d) {
    float r = sqrtf(a), t = 6.2831853f * b, x = r * cosf(t), y = r * sinf(t), z = sqrtf(fmaxf(0, 1 - a));
    float sign = copysignf(1.f, n[2]), p = -1.f / (sign + n[2]), q = n[0] * n[1] * p;
    d[0] = x * (1 + sign * n[0] * n[0] * p) + y * q + z * n[0];
    d[1] = x * sign * q + y * (sign + n[1] * n[1] * p) + z * n[1];
    d[2] = -x * sign * n[0] - y * n[1] + z * n[2];
    for (int k = 0; k < 3; k++) if (fabsf(d[k]) < 1e-7f) d[k] = 1e-7f;
}

// Light at points first … last. The ground lies at floor. Give a very low floor for none.
void light(const Scene *s, const float *points, const float *normals, int first, int last, int samples, int bounces,
           float albedo, float floor, float ground, float lift, float *out) {
    for (int i = first; i < last; i++) {
        uint32_t seed = (uint32_t)i * 2654435761u + 12345u;
        float turn = next(&seed), sum = 0;
        for (int k = 0; k < samples; k++) {
            float o[3], n[3], d[3], weight = 1;
            memcpy(n, normals + 3 * i, sizeof n);
            for (int c = 0; c < 3; c++) o[c] = points[3 * i + c] + n[c] * lift;
            // What is buried is judged at the surface.
            o[1] = fmaxf(o[1], floor + lift);
            float a = (k + .5f) / samples, b = k * .61803399f + turn;
            b -= floorf(b);
            for (int hop = 0;; hop++) {
                scatter(n, a, b, d);
                float reach = 1e9f;
                const Face *hit = trace(s, o, d, &reach);
                float under = d[1] < 0 ? (floor - o[1]) / d[1] : 1e9f;
                if (under < reach) { sum += weight * ground; break; }
                if (!hit) { sum += d[1] > 0 ? weight : 0; break; }
                if (hop == bounces) break;
                weight *= albedo;
                float size = sqrtf(hit->n[0] * hit->n[0] + hit->n[1] * hit->n[1] + hit->n[2] * hit->n[2]);
                float side = hit->n[0] * d[0] + hit->n[1] * d[1] + hit->n[2] * d[2] > 0 ? -1 : 1;
                for (int c = 0; c < 3; c++) n[c] = side * hit->n[c] / size, o[c] += d[c] * reach + n[c] * .002f;
                a = next(&seed), b = next(&seed);
            }
        }
        out[i] = sum / samples;
    }
}

static float gap(const float *lo, const float *hi, const float *p) {
    float sum = 0;
    for (int k = 0; k < 3; k++) { float d = fmaxf(0, fmaxf(lo[k] - p[k], p[k] - hi[k])); sum += d * d; }
    return sum;
}

static float dot(const float *a, const float *b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }

static float edge(const float *q, const float *e) {
    float t = fminf(1, fmaxf(0, dot(q, e) / fmaxf(dot(e, e), 1e-14f)));
    float d[3] = {q[0] - t * e[0], q[1] - t * e[1], q[2] - t * e[2]};
    return dot(d, d);
}

static float near_face(const Face *f, const float *p) {
    float q[3] = {p[0] - f->p[0], p[1] - f->p[1], p[2] - f->p[2]};
    float a = dot(f->u, f->u), b = dot(f->u, f->v), c = dot(f->v, f->v), x = dot(f->u, q), y = dot(f->v, q), size = a * c - b * b;
    if (size > 1e-14f) {
        float u = (c * x - b * y) / size, v = (a * y - b * x) / size;
        if (u >= 0 && v >= 0 && u + v <= 1) { float h = dot(q, f->n); return h * h / dot(f->n, f->n); }
    }
    float w[3] = {q[0] - f->u[0], q[1] - f->u[1], q[2] - f->u[2]}, e[3] = {f->v[0] - f->u[0], f->v[1] - f->u[1], f->v[2] - f->u[2]};
    return fminf(edge(q, f->u), fminf(edge(q, f->v), edge(w, e)));
}

// Distance from points to the surface.
void apart(const Scene *s, const float *points, int n, float *out) {
    for (int i = 0; i < n; i++) {
        const float *p = points + 3 * i;
        float best = 1e30f;
        int stack[128], top = 0;
        stack[top++] = 0;
        while (top) {
            const Node *node = s->nodes + stack[--top];
            if (gap(node->lo, node->hi, p) >= best) continue;
            if (node->n) { for (int k = node->a; k < node->a + node->n; k++) best = fminf(best, near_face(s->faces + k, p)); continue; }
            const Node *l = s->nodes + node->a;
            int left = gap(l->lo, l->hi, p) < gap(l[1].lo, l[1].hi, p);
            stack[top++] = node->a + left, stack[top++] = node->a + 1 - left;
        }
        out[i] = sqrtf(best);
    }
}
