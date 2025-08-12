package main

import (
	"encoding/json"
	"log"
	"math"
	"math/rand"
	"net/http"
	"os"
	"strconv"
	"time"
)

func rootHandler(w http.ResponseWriter, r *http.Request) {
	resp := map[string]any{
		"ok":      true,
		"service": "scalable-minikube-app",
		"hint":    "/cpu?ms=300 to stress CPU",
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(resp)
}

// /cpu?ms=300 — busy-loop to burn CPU for ~ms milliseconds
func cpuHandler(w http.ResponseWriter, r *http.Request) {
	msStr := r.URL.Query().Get("ms")
	if msStr == "" {
		msStr = "300"
	}
	ms, err := strconv.Atoi(msStr)
	if err != nil || ms < 1 {
		ms = 300
	}
	end := time.Now().Add(time.Duration(ms) * time.Millisecond)
	// Busy work
	for time.Now().Before(end) {
		_ = math.Sqrt(rand.Float64() * 1e7)
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]any{"ok": true, "burned_ms": ms})
}

func main() {
	mux := http.NewServeMux()
	mux.HandleFunc("/", rootHandler)
	mux.HandleFunc("/cpu", cpuHandler)

	port := os.Getenv("PORT")
	if port == "" {
		port = "3000"
	}
	srv := &http.Server{
		Addr:         ":" + port,
		Handler:      mux,
		ReadTimeout:  5 * time.Second,
		WriteTimeout: 30 * time.Second,
		IdleTimeout:  60 * time.Second,
	}

	log.Printf("listening on :%s", port)
	log.Fatal(srv.ListenAndServe())
}