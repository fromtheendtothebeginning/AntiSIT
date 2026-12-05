// 氛围层：四团缓慢漂移的极光 + 跟着指针走的光斑 + 一层很淡的网格。
// 全部是固定的合成层，不参与滚动重排。
export default function Aurora() {
  return (
    <>
      <div className="aurora" aria-hidden="true">
        <span className="a1" />
        <span className="a2" />
        <span className="a3" />
        <span className="a4" />
      </div>
      <div className="spot" aria-hidden="true" />
      <div className="bg-grid" aria-hidden="true" />
    </>
  );
}
