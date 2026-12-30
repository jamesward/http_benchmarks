package main

import (
	"encoding/json/v2"
	"log"
	"net/http"
)

type PingRequest struct {
	Message string `json:"message"`
}

type PingResponse struct {
	Message string `json:"message"`
	Status  string `json:"status"`
}

func main() {
	http.HandleFunc("/ping", func(w http.ResponseWriter, r *http.Request) {
		var req PingRequest
		if r.Body != nil && r.ContentLength > 0 {
			if err := json.UnmarshalRead(r.Body, &req); err != nil {
				http.Error(w, err.Error(), http.StatusBadRequest)
				return
			}
		} else {
			req.Message = "hello"
		}

		resp := PingResponse{
			Message: req.Message,
			Status:  "ok",
		}

		w.Header().Set("Content-Type", "application/json")
		if err := json.MarshalWrite(w, resp); err != nil {
			log.Printf("write response: %v", err)
		}
	})

	log.Println("listening on :8080")
	log.Fatal(http.ListenAndServe(":8080", nil))
}
