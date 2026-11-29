// マイグレーションの名前の形に当たらないので、流されない
export const migrate = () => {
  throw new Error("流されないはずのファイルが流されました");
};
