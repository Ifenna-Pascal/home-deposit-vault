export interface Deployment {
  deployed: boolean;
  name: string;
  chainId: number;
  startBlock: number;
  deployer: string;
  contracts: {
    usdc: string;
    registry: string;
    nft: string;
    sale: string;
    factory: string;
    vault: string;
  };
  defaultProgramId: number;
}
