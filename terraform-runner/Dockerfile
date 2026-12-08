# Terraform CLI runner for the KEDA-driven automation (Phase 5b).
# Terraform 1.17.3 zips were checked against HashiCorp's SHA256SUMS, whose GPG
# signature was verified against the HashiCorp Security key (C874011F...468F).
FROM alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS fetch
ARG TARGETARCH
ARG TF_VERSION=1.17.3
ARG TF_SHA256_AMD64=c020da3e2b9e6ab1484119034bfe4233aa2b1669fc10e2455edded020ccd0510
ARG TF_SHA256_ARM64=f776c79bfd8ab9c2ddef36a2a2c27b8b44f9cd0ab56f7e6ce1e39e5884a985db
RUN apk add --no-cache ca-certificates curl unzip
RUN set -eu; \
    case "$TARGETARCH" in \
      amd64) SHA="$TF_SHA256_AMD64" ;; \
      arm64) SHA="$TF_SHA256_ARM64" ;; \
      *) echo "unsupported arch: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    curl -fsSLO "https://releases.hashicorp.com/terraform/${TF_VERSION}/terraform_${TF_VERSION}_linux_${TARGETARCH}.zip"; \
    echo "${SHA}  terraform_${TF_VERSION}_linux_${TARGETARCH}.zip" | sha256sum -c -; \
    unzip "terraform_${TF_VERSION}_linux_${TARGETARCH}.zip" terraform; \
    chmod 0755 terraform

FROM alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf
RUN apk add --no-cache ca-certificates \
 && adduser -D -u 10001 -h /work runner
COPY --from=fetch /terraform /usr/local/bin/terraform
COPY entrypoint.sh destroy.sh ready.sh /usr/local/bin/
RUN chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/bin/destroy.sh /usr/local/bin/ready.sh
USER 10001:10001
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
