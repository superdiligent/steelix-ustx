ODIN      ?= odin
BUILD_DIR := build
TEST_BIN  := $(BUILD_DIR)/ustx_test

.PHONY: all help check vet test test-png preview clean

all: check test ## Check and test (default)

help: ## List targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

check: ## Strict check: unused variables/imports, shadowing, style
	$(ODIN) check . -no-entry-point -vet -strict-style

test: | $(BUILD_DIR) ## Run all tests
	$(ODIN) test . -out:$(TEST_BIN)

clean: ## Remove build output
	rm -rf $(BUILD_DIR)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)
