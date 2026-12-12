# import deploy config
# You can change the default deploy config with `make cnf="deploy_special.env" release`
dpl ?= deploy.env
include $(dpl)
export $(shell sed 's/=.*//' $(dpl))
IMAGE=$(DOCKER_REPO)/$(APP_NAME)
SHORT_SHA1 := $(shell git rev-parse --short HEAD)
TAG := $(shell git describe --tags --abbrev=0)
ORIGIN := $(shell git remote get-url origin)
SOURCE_COMMIT_SHORT := $(SHORT_SHA1)
DEBPROXY ?= live

all: buildx

# DOCKER TASKS
# Build the container
build: ## Build the container
	echo $(LOCAL_NAME)
	#docker build --pull -t $(LOCAL_NAME) .
	docker build --pull --build-arg "DEBPROXY=$(DEBPROXY)" -t $(DOCKER_REPO)/$(APP_NAME):$(VERSION) -t $(DOCKER_REPO)/$(APP_NAME):latest $(BUILD_ARG) .

buildx:
	#docker buildx build --pull --push --add-host="pear.php.net:192.168.14.222" --add-host="us.pear.php.net:192.168.14.222" --add-host="de.pear.php.net:192.168.14.222" --add-host="pecl.php.net:192.168.14.222" --add-host="pear.horde.org:192.168.14.222" --add-host="pear.nrk.io:192.168.14.222" --platform linux/amd64,linux/arm64 --build-arg "BUILD_DATE=$(BUILD_DATE)"  --build-arg "BUILD_VERSION=$(VERSION)" --build-arg "BUILD_REF=$(SOURCE_COMMIT_SHORT)" --build-arg "BUILD_ORIGIN=$(ORIGIN)" -t $(IMAGE):latest ${BUILD_ARG} .
	docker buildx build --no-cache --pull --push --platform linux/amd64,linux/arm64 --output type=image,oci-mediatypes=true,compression=zstd,compression-level=5,force-compression=true,push=true --build-arg "BUILD_DATE=$(BUILD_DATE)"  --build-arg "BUILD_VERSION=$(VERSION)" --build-arg "BUILD_REF=$(SOURCE_COMMIT_SHORT)" --build-arg "BUILD_ORIGIN=$(ORIGIN)" --build-arg "DEBPROXY=$(DEBPROXY)" -t $(IMAGE):latest ${BUILD_ARG} .
	@if ! test -f $(BUILD_NUMBER_FILE); then echo 0 > $(BUILD_NUMBER_FILE); fi
	@echo $$(($$(cat $(BUILD_NUMBER_FILE)) + 1)) > $(BUILD_NUMBER_FILE)
	@echo "create tag $(VERSION)"
	skopeo copy --all docker://$(IMAGE):latest docker://$(IMAGE):$(VERSION)
	skopeo copy --all docker://$(IMAGE):latest docker://$(IMAGE):trixie
	
build-nc: ## Build the container without caching
	#docker build --pull --no-cache -t $(LOCAL_NAME) .
	docker buildx build --no-cache --pull --push --platform linux/amd64,linux/arm64 --build-arg "DEBPROXY=$(DEBPROXY)" -t $(DOCKER_REPO)/$(APP_NAME):$(VERSION) -t $(DOCKER_REPO)/$(APP_NAME):latest $(BUILD_ARG) .
	
run: ## Run container on port configured in `config.env`
	@[ -f ./config.env ] && docker run -i -t --rm --env-file=./config.env --entrypoint '' --name="$(LOCAL_NAME)" $(LOCAL_NAME) $(SHELL) || docker run -i -t --rm --entrypoint '' --name="$(LOCAL_NAME)" $(LOCAL_NAME) $(SHELL)

up: build run ## Run container on port configured in `config.env` (Alias to run)

stop: ## Stop and remove a running container
	docker stop $(LOCAL_NAME); docker rm $(LOCAL_NAME)

release: buildx ## Make a release by building and publishing the `{version}` ans `latest` tagged containers to ECR

# Docker publish
publish:  publish-latest publish-version ## Publish the `{version}` ans `latest` tagged containers to ECR

publish-latest: tag-latest ## Publish the `latest` taged container to ECR
	@echo 'publish latest to $(DOCKER_REPO)'
	docker push $(DOCKER_REPO)/$(APP_NAME):latest

publish-version: tag-version ## Publish the `{version}` taged container to ECR
	@echo 'publish $(VERSION) to $(DOCKER_REPO)'
	docker push $(DOCKER_REPO)/$(APP_NAME):$(VERSION)

# Docker tagging
tag: tag-latest tag-version ## Generate container tags for the `{version}` ans `latest` tags

tag-latest: ## Generate container `{version}` tag
	@echo 'create tag latest'
	docker tag $(LOCAL_NAME) $(DOCKER_REPO)/$(APP_NAME):latest

tag-version: ## Generate container `latest` tag
	@echo 'create tag $(VERSION)'
	docker tag $(LOCAL_NAME) $(DOCKER_REPO)/$(APP_NAME):$(VERSION)

# HELPERS

# generate script to login to aws docker repo
CMD_REPOLOGIN := "eval $$\( aws ecr"
ifdef AWS_CLI_PROFILE
CMD_REPOLOGIN += " --profile $(AWS_CLI_PROFILE)"
endif
ifdef AWS_CLI_REGION
CMD_REPOLOGIN += " --region $(AWS_CLI_REGION)"
endif
CMD_REPOLOGIN += " get-login --no-include-email \)"

# login to AWS-ECR
repo-login: ## Auto login to AWS-ECR unsing aws-cli
	@eval $(CMD_REPOLOGIN)

version: ## Output the current version
	@echo $(VERSION)


harvest:
	mkdir -p pear-cache
	rm -rf pear-cache.new
	docker build --no-cache --build-arg "DEBPROXY=$(DEBPROXY)" -f Dockerfile.harvest -o pear-cache.new .
	rm -rf pear-cache
	mv pear-cache.new pear-cache
