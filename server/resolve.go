package main

import (
	"context"
	"errors"
	"fmt"
	"html"
	"io"
	"net/http"
	"net/url"
	"path"
	"regexp"
	"strings"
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
	vkEmbedHrefRe = regexp.MustCompile(`https?://(?:vkvideo\.ru|vk\.com)/video_ext\.php\?[^"'\s<>\\]+`)
	vkHashParamRe = regexp.MustCompile(`(?:[?&]|&amp;)hash=([A-Za-z0-9_-]{8,64})`)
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
		if oid != "" && id != "" {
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
	return q.Get("oid") != "" && q.Get("id") != ""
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

	client := &http.Client{Timeout: 6 * time.Second}
	resp, err := client.Do(req)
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
