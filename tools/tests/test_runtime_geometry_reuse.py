"""Geometry hashes and bounds reused for unchanged static draws (runtime patch 0139, ADR 0401)."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches

ROW = ('|rtx.reuseGeometryHashes|bool|True|||CPU performance optimization\\. A draw from static \\(not '
       'D3DUSAGE\\_DYNAMIC\\) vertex and index buffers whose bytes are unchanged')


class GeometryReuseTests(unittest.TestCase):
    def setUp(self):
        self.patch = patches.read(patches.one_patch(139))

    def test_option_declared_and_documented(self):
        header = patches.added_lines(self.patch, 'src/d3d9/d3d9_rtx.h')
        self.assertIn('RTX_OPTION("rtx", bool, reuseGeometryHashes, true,', header)
        # The generated option table the fork's test_documentation compares with the runtime's own.
        self.assertIn(ROW, patches.added_lines(self.patch, 'RtxOptions.md'))

    def test_buffers_count_their_writes(self):
        buffer = patches.added_lines(self.patch, 'src/d3d9/d3d9_common_buffer.h')
        self.assertIn('uint64_t remixUid() const { return m_remixUid; }', buffer)
        self.assertIn('void markRemixWritten() { m_remixWriteGeneration.fetch_add(1, std::memory_order_acq_rel); }', buffer)
        self.assertIn('const uint64_t              m_remixUid = nextRemixUid();', buffer)
        # ProcessVertices writes the destination's bytes on the GPU.
        self.assertIn('if (state) {\n        markRemixWritten();', buffer)
        # Ids are never reused: a process-wide counter that starts at 1.
        self.assertIn('static std::atomic<uint64_t> s_next = { 1 };', patches.added_lines(self.patch, 'src/d3d9/d3d9_common_buffer.cpp'))
        device = patches.file_block(self.patch, 'src/d3d9/d3d9_device.cpp')
        # Every lock that may write, and every unlock (a draw made during the lock saw bytes still being written).
        self.assertIn('+    if (!(Flags & D3DLOCK_READONLY))\n+      pResource->markRemixWritten();', device)
        self.assertRegex(device, r'\+    pResource->markRemixWritten\(\);\n\+    // NV-DXVK end\n\+\n     if \(pResource->DecrementLockCount\(\) != 0\)')

    def test_the_key_names_the_bytes(self):
        header = patches.added_lines(self.patch, 'src/d3d9/d3d9_rtx.h')
        for field in ('positionGeneration', 'texcoordGeneration', 'indexGeneration', 'positionOffset', 'texcoordOffset',
                      'descriptorHash', 'layoutHash', 'vertexShaderHash', 'rule', 'positionStride', 'positionType',
                      'texcoordStride', 'texcoordType', 'vertexCount', 'indexStart', 'indexCount', 'indexType',
                      'topology', 'maxIndex'):
            self.assertRegex(header, rf'uint(32|64)_t {field} = 0;', field)
        # Compared and hashed as bytes, so it must have no padding.
        self.assertIn('static_assert(sizeof(GeometryReuseKey) == 12 * 8 + 10 * 4,', header)
        rtx = patches.added_lines(self.patch, 'src/d3d9/d3d9_rtx.cpp')
        lookup = rtx[rtx.index('D3D9Rtx::findGeometryReuse('):rtx.index('void D3D9Rtx::pruneGeometryReuse()')]
        # Only static buffers no lock holds, read from their current slice, without debug data, with the option on.
        self.assertIn('!(buffer->Desc()->Usage & D3DUSAGE_DYNAMIC) && buffer->GetLockCount() == 0', lookup)
        self.assertIn('if (!usable(draw.position.buffer) || draw.position.orphan) {', lookup)
        self.assertIn('if (texcoords && (!usable(draw.texcoord.buffer) || draw.texcoord.orphan)) {', lookup)
        self.assertIn('if (indexed && !usable(draw.indexBuffer)) {', lookup)
        self.assertIn('if (!reuseGeometryHashes() || collectDebugData) {', lookup)
        for line in ('key.positionGeneration = draw.position.buffer->remixWriteGeneration();',
                     'key.texcoordGeneration = draw.texcoord.buffer->remixWriteGeneration();',
                     'key.indexGeneration = draw.indexBuffer->remixWriteGeneration();',
                     'key.vertexShaderHash = vertexShaderHash;',
                     'key.rule = uint64_t(RtxOptions::geometryHashGenerationRule().raw());'):
            self.assertIn(line, lookup)
        # processVertices records each hashed element's source; each draw starts from none.
        self.assertIn('source.offset = uint64_t(vertexOffset) + element.Offset;', rtx)
        self.assertIn('source.orphan = !(ctx.buffer.getSliceHandle() == ctx.mappedSlice);', rtx)
        self.assertIn('m_geometryReuseDraw = {};', rtx)

    def test_hashes_and_bounds_are_reused(self):
        added = patches.added_lines(self.patch, 'src/d3d9/d3d9_rtx_geometry.cpp')
        removed = patches.removed_lines(self.patch, 'src/d3d9/d3d9_rtx_geometry.cpp')
        # The holds on the buffers move after the lookup: a hit takes none and schedules only a copy of the hashes.
        self.assertIn('vertexRegions[VertexRegions::Position].ref->acquire(DxvkAccess::Read);', removed)
        self.assertLess(added.index('findGeometryReuse('),
                        added.index('vertexRegions[VertexRegions::Position].ref->acquire(DxvkAccess::Read);'))
        self.assertLess(added.index('findGeometryReuse('), added.index('indexBufferRef->acquire(DxvkAccess::Read);'))
        self.assertIn('return scheduleGeometryJob([reuse]() -> GeometryHashes {\n        return reuse->hashes;', added)
        self.assertIn('collectDebugData, reuse]() -> GeometryHashes {', added)
        self.assertIn('if (reuse) {\n        reuse->storeHashes(hashes);', added)
        # Bounds: the same entry, taken from computeHash's lookup.
        self.assertIn('std::shared_ptr<GeometryReuseEntry> reuse = std::move(m_geometryReuseDraw.entry);', added)
        self.assertIn('return reuse->bounds;', added)
        self.assertIn('vertexStride, vertexBuffer, reuse]()->AxisAlignedBoundingBox {', added)
        self.assertIn('reuse->storeBounds(boundingBox);', added)
        block = patches.file_block(self.patch, 'src/d3d9/d3d9_rtx_geometry.cpp')
        self.assertLess(block.index('hashes.precombine();'), block.index('reuse->storeHashes(hashes);'))
        # The first finished job stores; later ones and readers never write after the flag.
        header = patches.added_lines(self.patch, 'src/d3d9/d3d9_rtx.h')
        self.assertIn('if (!hashesReady.load(std::memory_order_relaxed)) {', header)
        self.assertIn('hashesReady.store(true, std::memory_order_release);', header)
        self.assertIn('hashes.debugData = nullptr;', header)

    def test_entries_age_out(self):
        rtx = patches.added_lines(self.patch, 'src/d3d9/d3d9_rtx.cpp')
        self.assertIn('if ((m_geometryReuseFrame & 63) == 0 || (!reuseGeometryHashes() && !m_geometryReuse.empty())) {', rtx)
        self.assertIn('constexpr uint64_t kIdleFrames = 600;', rtx)
        self.assertIn('if (!reuseGeometryHashes() || m_geometryReuse.size() > kMaxEntries) {', rtx)
        # The draw statistics line counts them.
        self.assertIn('" reuseHits=", stats.reuseHits, " reuseMisses=", stats.reuseMisses,', rtx)


if __name__ == '__main__':
    unittest.main()
