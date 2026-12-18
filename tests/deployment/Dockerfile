FROM ubuntu:24.04@sha256:b70dd3c4c01054b2d52f59986b17a9b070612a0a8eee1bc8a8dde885bd120e18
RUN apt-get update && apt-get install -y --no-install-recommends python3 util-linux passwd shellcheck ca-certificates && rm -rf /var/lib/apt/lists/*
RUN touch /etc/fleetops-deployment-test-container
COPY scripts/deployment /source
COPY tests/deployment /tests
ENV FLEETOPS_DEPLOY_TEST_CONTAINER=1
RUN bash -n /source/deploy-release.sh && shellcheck /source/deploy-release.sh
CMD ["python3", "-m", "unittest", "discover", "-s", "/tests", "-v"]
