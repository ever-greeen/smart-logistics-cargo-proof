# Smart Logistics & Cargo Proof System

A blockchain-powered supply chain solution that creates an immutable, verifiable chain of custody for cargo shipments from origin to destination.

## Overview

The Smart Logistics & Cargo Proof System leverages the Stacks blockchain to provide cryptographic proof of custody for cargo throughout the shipping process. Each scan (QR/NFC) creates a signed, on-chain record of handovers, with optional GPS and IoT telemetry anchored to verify location, temperature, shock events, and compliance metrics.

Designed for shipping lines, e-commerce warehouses, airports, and logistics providers, this system eliminates paper-based proof-of-delivery disputes and provides auditable, tamper-proof cargo tracking.

## Key Features

- **Immutable Chain of Custody**: Every cargo handover is cryptographically signed and recorded on-chain
- **Real-time GPS/IoT Integration**: Anchor sensor data (temperature, shock, GPS coordinates) to cargo movements
- **Tamper-proof Verification**: Append-only event logs prevent replay attacks and unauthorized modifications
- **Automated Compliance**: Flag route deviations, temperature excursions, and SLA violations automatically
- **Dispute Resolution**: Evidence-based dispute handling with DAO governance
- **Privacy-first Design**: Sensitive manifest details stored off-chain; only hashes recorded on-chain
- **Multi-stakeholder Access**: Role-based permissions for shippers, carriers, handlers, auditors, and verifiers

## Architecture

### Core Smart Contracts

1. **cargo-ledger**: Registers cargo units, containers, and planned route legs with hashed manifests
2. **delivery-proof**: Records custody changes and final delivery with signed proofs and timestamps
3. **handover-registry**: Maintains an append-only chain of custody linking each event to prevent tampering
4. **iot-gps-oracle**: Anchors hashed IoT telemetry windows (GPS, temperature, shock sensors) to cargo IDs
5. **registry-index**: Provides queryable views by cargo ID, container, route leg, handler, and status
6. **governance-dao**: Manages allowlists, route policies, SLA thresholds, and access controls

## Use Cases

### Shipping & Freight
- Ocean container tracking with port-to-port verification
- Multi-modal shipments (sea → rail → truck)
- Cold chain monitoring for pharmaceuticals and perishables

### E-commerce & Warehousing
- Last-mile delivery proof with geolocation
- Package authenticity verification
- Returns and reverse logistics tracking

### Aviation & High-value Cargo
- Airport-to-airport chain of custody
- Compliance with customs and security regulations
- Temperature-sensitive cargo (vaccines, biologics)

### Insurance & Claims
- Automated parametric insurance triggers
- Reduced disputes with cryptographic proof
- Auditable evidence for claims processing

## How It Works

### 1. Registration
- Shipper or WMS registers cargo with unique ID, route plan, and manifest hash
- System generates QR/NFC tokens for each cargo unit or container
- Route legs are locked once first handover occurs

### 2. Handover Scanning
- Authorized handlers scan QR/NFC token at each custody transfer point
- Handler's wallet signs the transaction with timestamp and optional geohash
- Smart contract validates role permissions and expected route leg
- Event is recorded on-chain and linked to previous event (prevents replays)

### 3. Telemetry Anchoring
- IoT devices stream GPS coordinates, temperature, humidity, shock data
- Oracle hashes telemetry windows and anchors them to specific cargo + route leg
- Optional third-party verifier attestations for enhanced audit trail
- Automatic flagging of deviations (geo-corridor violations, temp excursions)

### 4. Delivery & Proof
- Final handler performs delivery scan with receiver signature
- Status marked as "Delivered" and route is closed
- Public proof page generated showing complete timeline and telemetry
- Proof includes Merkle root for quick integrity verification

### 5. Exception Handling
- System flags exceptions: late delivery, route deviation, temperature breach, long idle
- Disputes can be raised with evidence hash submitted on-chain
- DAO governance resolves disputes; outcome labeled but never deleted
- Historical integrity maintained for audit purposes

## Data Model

### On-chain (Minimal, Privacy-preserving)
- Cargo metadata: ID, owner, shipper, receiver, status, route hash
- Handover events: event ID, cargo ID, from/to principals, timestamp, geohash, proof hash
- Telemetry anchors: cargo ID, leg ID, time window, geo bounds hash, sensor data hash
- Governance: allowlists, policies, SLA thresholds

### Off-chain (Detailed, Confidential)
- Full manifests (item lists, HS codes, values)
- High-resolution GPS traces (polylines)
- Temperature curves and sensor readings
- Photos, signatures, POD PDFs
- Root hashes of off-chain data stored on-chain for verification

## Security & Privacy

- **Anti-replay Protection**: Each handover links to previous event ID with nonce
- **Role-based Access**: Handlers, shippers, auditors, and oracles must be allowlisted
- **Privacy by Design**: Only hashes and minimal metadata on-chain; full data in private databases or IPFS
- **Immutability**: Append-only logs; disputes are flagged, not deleted
- **Smart Contract Audits**: All contracts undergo security review before deployment

## Governance & Economics

- **DAO-managed Policies**: Handler allowlists, route corridor geofences, SLA thresholds, disclosure rules
- **Optional Token Economics**: $CARGO token for fees, staking, and governance voting
- **Slashing Mechanisms**: Penalties for fraudulent scans or oracle manipulation
- **Fee Schedule**: Per-registration, per-handover, and per-delivery fees (adjustable by DAO)
- **Incentives**: Discounts for high telemetry coverage and compliance

## Benefits

### For Shippers
- End-to-end provenance visibility
- Reduced claims and disputes
- Faster customs clearance with machine-readable proofs

### For Carriers & Handlers
- Cryptographic proof of proper custody
- Protection against false claims
- Automated exception alerts

### For Insurers & Regulators
- Auditable, tamper-proof records
- Real-time risk monitoring
- Automated claims processing

### For Receivers
- Delivery verification with proof of condition
- Transparent timeline from origin to destination
- Dispute resolution with evidence

## Technology Stack

- **Blockchain**: Stacks (Bitcoin-anchored smart contracts)
- **Smart Contract Language**: Clarity
- **Development Framework**: Clarinet
- **Off-chain Storage**: IPFS, Filecoin, or enterprise databases
- **IoT Integration**: GPS devices, temperature sensors, shock monitors, NFC/RFID readers
- **Standards**: GS1 EPCIS concepts, EDIFACT messaging

## Getting Started

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) installed
- Stacks wallet for contract deployment
- Node.js for testing (optional)

### Installation

```bash
# Clone the repository
git clone https://github.com/ever-greeen/smart-logistics-cargo-proof.git
cd smart-logistics-cargo-proof

# Check contract syntax
clarinet check

# Run tests
clarinet test

# Open console for interactive testing
clarinet console
```

### Contract Deployment

```bash
# Deploy to testnet
clarinet deploy --testnet

# Deploy to mainnet (after thorough testing)
clarinet deploy --mainnet
```

## Project Structure

```
smart-logistics-cargo-proof/
├── contracts/
│   ├── cargo-ledger.clar
│   ├── delivery-proof.clar
│   ├── handover-registry.clar
│   ├── iot-gps-oracle.clar
│   ├── registry-index.clar
│   └── governance-dao.clar
├── tests/
│   └── [contract test files]
├── settings/
│   ├── Devnet.toml
│   ├── Testnet.toml
│   └── Mainnet.toml
├── Clarinet.toml
└── README.md
```

## Roadmap

### Phase 1: Core Functionality (Current)
- ✅ Cargo registration and route planning
- ✅ Handover scanning and chain of custody
- ✅ Basic telemetry anchoring
- ✅ Delivery proof generation

### Phase 2: Enhanced Features
- Multi-signature approvals for high-value cargo
- Automated SLA violation alerts
- Integration with major WMS/TMS systems
- Mobile apps for handlers (iOS/Android)

### Phase 3: Advanced Capabilities
- Zero-knowledge proofs for privacy-preserving corridor compliance
- Geo-fenced smart locks with automated door controls
- Parametric insurance integration with automated payouts
- Machine learning for predictive route optimization

## Contributing

Contributions are welcome! Please follow these guidelines:
1. Fork the repository
2. Create a feature branch
3. Write tests for new functionality
4. Ensure all tests pass with `clarinet test`
5. Submit a pull request with clear description

## License

MIT License - see LICENSE file for details

## Support & Contact

- **Issues**: Open an issue on GitHub
- **Documentation**: [Full API docs](./docs)
- **Community**: Join our Discord server
- **Email**: chiduemeevergreen@gmail.com

## Acknowledgments

Built with Clarity on Stacks blockchain, leveraging Bitcoin's security for supply chain integrity.

---

**Note**: This is a production-ready system designed for real-world logistics operations. All smart contracts should undergo thorough security audits before mainnet deployment with high-value cargo.
