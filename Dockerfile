# Sam's Monday Desk on InterSystems Supply Chain Orchestrator Community Edition
FROM containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3

# Contest dataset (CrunchCo "Holiday Rush" snapshot), fetched from the organizers' repo at a pinned commit
ARG DATASET_REPO=https://raw.githubusercontent.com/isc-chlangle/sc-developer-contest-setup
ARG DATASET_COMMIT=90f15b90705043aab2cd79092db925acc3604a62

USER root
RUN mkdir -p /opt/monday && chown -R ${ISC_PACKAGE_MGRUSER}:${ISC_PACKAGE_IRISGROUP} /opt/monday
USER ${ISC_PACKAGE_MGRUSER}
WORKDIR /opt/monday

# CSVs already in ./dataset are kept (bring your own data); missing ones are downloaded
COPY --chown=${ISC_PACKAGE_MGRUSER}:${ISC_PACKAGE_IRISGROUP} dataset dataset
RUN for f in BOM carriers customers demandPlan inventoryThresholds locations productInventory products \
             purchaseOrderLines purchaseOrders salesOrderLines salesOrders salesShipmentLines salesShipments \
             suppliers supplyShipmentLines supplyShipments; do \
      [ -s "dataset/$f.csv" ] || curl -fsSL "$DATASET_REPO/$DATASET_COMMIT/dataset/$f.csv" -o "dataset/$f.csv" || exit 1; \
    done

COPY --chown=${ISC_PACKAGE_MGRUSER}:${ISC_PACKAGE_IRISGROUP} src src
COPY --chown=${ISC_PACKAGE_MGRUSER}:${ISC_PACKAGE_IRISGROUP} web web
COPY --chown=${ISC_PACKAGE_MGRUSER}:${ISC_PACKAGE_IRISGROUP} iris.script iris.script

# compile the classes, load the data, build cubes, register KPIs, web apps and the humidity feed
RUN iris start IRIS \
 && iris session IRIS < iris.script \
 && iris stop IRIS quietly
