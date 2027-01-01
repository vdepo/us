package main

import (
	"context"
	"errors"
	"fmt"
	"html"
	"io"
	"net"
	"net/http"
	"net/url"
	"path"
	"regexp"
	"strings"
	"sync"
	"time"
)

type ResolvedMedia struct {
	Provider  string `json:"provider"`
	VideoID   string `json:"videoId"`
	EmbedURL  string `json:"embedUrl"`
	SourceURL string `json:"sourceUrl"`
}

var (
	vkVideoPairRe = regexp.MustCompile(`(?:video|clip)(-?\d+)_(\d+)`)
	vkOIDRe       = regexp.MustCompile(`^-?\d+$`)
	vkIDRe        = regexp.MustCompile(`^\d+$`)
	vkEmbedHrefRe = regexp.MustCompile(`https?://(?:vkvideo\.ru|vk\.com)/video_ext\.php\?[^"'\s<>\\]+`)
	vkHashParamRe = regexp.MustCompile(`(?:[?&]|&amp;)hash=([A-Za-z0-9_-]{8,64})`)
	vkHTTPClient  = &http.Client{
		Timeout: 6 * time.Second,
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			if len(via) >= 5 {
				return errors.New("too many redirects")
			}
			if (req.URL.Scheme != "https" && req.URL.Scheme != "http") || !isVKHost(req.URL.Host) {
				return errors.New("redirect to non-vk host blocked")
			}
			return nil
		},
	}
)

func isVKHost(host string) bool {
	h := strings.ToLower(strings.TrimPrefix(strings.TrimPrefix(host, "www."), "m."))
	return h == "vk.com" || h == "vkvideo.ru"
}

func parseVKURL(raw string) (oid, id, hash string, ok bool) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "", "", "", false
	}
	if !strings.Contains(trimmed, "://") {
		trimmed = "https://" + trimmed
	}
	u, err := url.Parse(trimmed)
	if err != nil || !isVKHost(u.Host) {
		return "", "", "", false
	}

	q := u.Query()
	if strings.Contains(u.Path, "video_ext.php") {
		oid = strings.TrimSpace(q.Get("oid"))
		id = strings.TrimSpace(q.Get("id"))
		hash = strings.TrimSpace(q.Get("hash"))
		if vkOIDRe.MatchString(oid) && vkIDRe.MatchString(id) {
			return oid, id, hash, true
		}
	}

	if m := vkVideoPairRe.FindStringSubmatch(u.Path); len(m) == 3 {
		return m[1], m[2], strings.TrimSpace(q.Get("hash")), true
	}

	if z := q.Get("z"); z != "" {
		if m := vkVideoPairRe.FindStringSubmatch(z); len(m) == 3 {
			return m[1], m[2], "", true
		}
	}

	return "", "", "", false
}

func buildVKEmbedURL(oid, id, hash string) string {
	vals := url.Values{}
	vals.Set("oid", oid)
	vals.Set("id", id)
	if hash != "" {
		vals.Set("hash", hash)
	}
	vals.Set("js_api", "1")
	vals.Set("hd", "2")
	return "https://vkvideo.ru/video_ext.php?" + vals.Encode()
}

func isValidVKEmbedURL(raw string) bool {
	u, err := url.Parse(strings.TrimSpace(raw))
	if err != nil || (u.Scheme != "https" && u.Scheme != "http") || !isVKHost(u.Host) {
		return false
	}
	if !strings.Contains(u.Path, "video_ext.php") {
		return false
	}
	q := u.Query()
	return vkOIDRe.MatchString(strings.TrimSpace(q.Get("oid"))) && vkIDRe.MatchString(strings.TrimSpace(q.Get("id")))
}

func isDirectMediaURL(raw string) bool {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return false
	}
	u, err := url.Parse(trimmed)
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
		return false
	}
	ext := strings.ToLower(path.Ext(u.Path))
	switch ext {
	case ".mp4", ".m3u8", ".webm", ".mov", ".m4v", ".ogv":
		return true
	default:
		return false
	}
}

func fetchVKHash(ctx context.Context, oid, id string) string {
	reqCtx, cancel := context.WithTimeout(ctx, 6*time.Second)
	defer cancel()

	pageURL := fmt.Sprintf("https://vkvideo.ru/video%s_%s", oid, id)
	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, pageURL, nil)
	if err != nil {
		return ""
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15")
	req.Header.Set("Accept-Language", "ru-RU,ru;q=0.9,en;q=0.8")

	resp, err := vkHTTPClient.Do(req)
	if err != nil {
		return ""
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return ""
	}

	bodyBytes, err := io.ReadAll(io.LimitReader(resp.Body, 512*1024))
	if err != nil {
		return ""
	}
	body := html.UnescapeString(string(bodyBytes))

	for _, match := range vkEmbedHrefRe.FindAllString(body, 6) {
		if u, err := url.Parse(match); err == nil {
			q := u.Query()
			if q.Get("oid") == oid && q.Get("id") == id {
				if h := strings.TrimSpace(q.Get("hash")); h != "" {
					return h
				}
			}
		}
	}

	if m := vkHashParamRe.FindStringSubmatch(body); len(m) == 2 {
		return m[1]
	}
	return ""
}

func resolveMediaURL(ctx context.Context, raw string) (ResolvedMedia, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return ResolvedMedia{}, errors.New("empty url")
	}

	if ytID := extractYouTubeID(trimmed); ytID != "" {
		return ResolvedMedia{
			Provider:  "youtube",
			VideoID:   ytID,
			EmbedURL:  "",
			SourceURL: "https://youtu.be/" + ytID,
		}, nil
	}

	if oid, id, hash, ok := parseVKURL(trimmed); ok {
		if hash == "" {
			hash = fetchVKHash(ctx, oid, id)
		}
		return ResolvedMedia{
			Provider:  "vk",
			VideoID:   oid + "_" + id,
			EmbedURL:  buildVKEmbedURL(oid, id, hash),
			SourceURL: fmt.Sprintf("https://vkvideo.ru/video%s_%s", oid, id),
		}, nil
	}

	if isDirectMediaURL(trimmed) {
		return ResolvedMedia{
			Provider:  "direct",
			VideoID:   trimmed,
			EmbedURL:  trimmed,
			SourceURL: trimmed,
		}, nil
	}

	return ResolvedMedia{}, errors.New("unsupported media url")
}

type resolveCacheEntry struct {
	media     ResolvedMedia
	expiresAt time.Time
}

type resolveInflight struct {
	done  chan struct{}
	media ResolvedMedia
	err   error
}

type resolveCache struct {
	mu         sync.RWMutex
	ttl        time.Duration
	maxEntries int
	items      map[string]resolveCacheEntry
	inflight   map[string]*resolveInflight
}

func newResolveCache(ttl time.Duration, maxEntries int) *resolveCache {
	if ttl <= 0 {
		ttl = 5 * time.Minute
	}
	if maxEntries <= 0 {
		maxEntries = 512
	}
	return &resolveCache{
		ttl:        ttl,
		maxEntries: maxEntries,
		items:      make(map[string]resolveCacheEntry, 64),
		inflight:   make(map[string]*resolveInflight),
	}
}

func (c *resolveCache) get(key string, now time.Time) (ResolvedMedia, bool) {
	if c == nil {
		return ResolvedMedia{}, false
	}
	c.mu.RLock()
	entry, ok := c.items[key]
	c.mu.RUnlock()
	if !ok || now.After(entry.expiresAt) {
		return ResolvedMedia{}, false
	}
	return entry.media, true
}

func (c *resolveCache) set(key string, media ResolvedMedia, now time.Time) {
	if c == nil {
		return
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if len(c.items) >= c.maxEntries {
		for k, v := range c.items {
			if now.After(v.expiresAt) {
				delete(c.items, k)
			}
		}
		if len(c.items) >= c.maxEntries {
			var oldestKey string
			var oldestExp time.Time
			first := true
			for k, v := range c.items {
				if first || v.expiresAt.Before(oldestExp) {
					oldestKey = k
					oldestExp = v.expiresAt
					first = false
				}
			}
			if !first {
				delete(c.items, oldestKey)
			}
		}
	}
	c.items[key] = resolveCacheEntry{
		media:     media,
		expiresAt: now.Add(c.ttl),
	}
}

func resolveMediaURLCached(ctx context.Context, raw string, cache *resolveCache) (ResolvedMedia, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return ResolvedMedia{}, errors.New("empty url")
	}
	now := time.Now()
	if media, ok := cache.get(trimmed, now); ok {
		return media, nil
	}
	if cache == nil {
		return resolveMediaURL(ctx, trimmed)
	}
	cache.mu.Lock()
	if entry, ok := cache.items[trimmed]; ok && !now.After(entry.expiresAt) {
		cache.mu.Unlock()
		return entry.media, nil
	}
	if call, ok := cache.inflight[trimmed]; ok {
		cache.mu.Unlock()
		select {
		case <-call.done:
			return call.media, call.err
		case <-ctx.Done():
			return ResolvedMedia{}, ctx.Err()
		}
	}
	call := &resolveInflight{done: make(chan struct{})}
	cache.inflight[trimmed] = call
	cache.mu.Unlock()

	var (
		media ResolvedMedia
		err   error
	)
	defer func() {
		call.media = media
		call.err = err
		cache.mu.Lock()
		delete(cache.inflight, trimmed)
		close(call.done)
		cache.mu.Unlock()
	}()

	media, err = resolveMediaURL(context.WithoutCancel(ctx), trimmed)
	if err == nil && (media.Provider != "vk" || strings.Contains(media.EmbedURL, "hash=")) {
		cache.set(trimmed, media, time.Now())
	}
	return media, err
}

type ipBucket struct {
	tokens float64
	last   time.Time
}

type ipRateLimiter struct {
	mu      sync.Mutex
	burst   float64
	rate    float64
	buckets map[string]*ipBucket
}

func newIPRateLimiter(burst, ratePerSec float64) *ipRateLimiter {
	if burst <= 0 {
		burst = 10
	}
	if ratePerSec <= 0 {
		ratePerSec = 2
	}
	return &ipRateLimiter{
		burst:   burst,
		rate:    ratePerSec,
		buckets: make(map[string]*ipBucket, 64),
	}
}

func (l *ipRateLimiter) allow(ip string, now time.Time) bool {
	if l == nil {
		return true
	}
	l.mu.Lock()
	defer l.mu.Unlock()

	if len(l.buckets) > 512 {
		cutoff := now.Add(-5 * time.Minute)
		for k, b := range l.buckets {
			if b.last.Before(cutoff) {
				delete(l.buckets, k)
			}
		}
		if len(l.buckets) >= 4096 {
			if _, exists := l.buckets[ip]; !exists {
				return false
			}
		}
	}

	b, ok := l.buckets[ip]
	if !ok {
		b = &ipBucket{tokens: l.burst, last: now}
		l.buckets[ip] = b
	} else {
		elapsed := now.Sub(b.last).Seconds()
		if elapsed > 0 {
			b.tokens += elapsed * l.rate
			if b.tokens > l.burst {
				b.tokens = l.burst
			}
			b.last = now
		}
	}
	if b.tokens < 1.0 {
		return false
	}
	b.tokens -= 1.0
	return true
}

func clientIPFromRequest(r *http.Request) string {
	host, _, err := net.SplitHostPort(strings.TrimSpace(r.RemoteAddr))
	if err != nil {
		host = strings.TrimSpace(r.RemoteAddr)
	}
	if ip := net.ParseIP(host); ip != nil && ip.IsLoopback() {
		if xri := strings.TrimSpace(r.Header.Get("X-Real-IP")); xri != "" {
			return xri
		}
		if xff := strings.TrimSpace(r.Header.Get("X-Forwarded-For")); xff != "" {
			if first, _, _ := strings.Cut(xff, ","); strings.TrimSpace(first) != "" {
				return strings.TrimSpace(first)
			}
		}
	}
	if host == "" {
		return "unknown"
	}
	return host
}
