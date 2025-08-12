# Build
FROM golang:1.22-alpine AS builder
WORKDIR /src
COPY app/go.mod .
RUN go mod download
COPY app/ .
RUN CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o /bin/app

# Run
FROM gcr.io/distroless/base-debian12
WORKDIR /app
COPY --from=builder /bin/app /app/app
EXPOSE 3000
USER 65532:65532
ENTRYPOINT ["/app/app"]
