FROM golang:1.24-alpine AS builder
WORKDIR /src

COPY go.mod go.sum ./
RUN go mod download

COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/us-server .

FROM alpine:3.21
RUN adduser -D -H -u 10001 us
USER us

COPY --from=builder /out/us-server /usr/local/bin/us-server

ENV PORT=8765
EXPOSE 8765

ENTRYPOINT ["/usr/local/bin/us-server"]
