-- The second half of cl_40_damage.lua, which the loader includes right before this file: a server sends no
-- client Lua file over 64 KB compressed (native loader, ADR 0418). The first half hands over its file-level
-- locals this half uses, as they are once it has run.
local DamageLocals = BBS.DamageLocals
local ApplyPaintJob = DamageLocals.ApplyPaintJob
local BODYGROUP_FILTER_FORMAT = DamageLocals.BODYGROUP_FILTER_FORMAT
local BodygroupHelpers = DamageLocals.BodygroupHelpers
local BuildAffectedUVResult = DamageLocals.BuildAffectedUVResult
local COLOR_ERROR = DamageLocals.COLOR_ERROR
local COLOR_OK = DamageLocals.COLOR_OK
local COLOR_PENDING = DamageLocals.COLOR_PENDING
local COLOR_SKIP = DamageLocals.COLOR_SKIP
local DAMAGE_MATERIAL_FORMAT = DamageLocals.DAMAGE_MATERIAL_FORMAT
local DamageSmoothingSettings = DamageLocals.DamageSmoothingSettings
local EnsureDamagePreviewMaterials = DamageLocals.EnsureDamagePreviewMaterials
local FindSubmaterial = DamageLocals.FindSubmaterial
local FinishCompatibilityRefreshQueueRecord = DamageLocals.FinishCompatibilityRefreshQueueRecord
local GeneratedVMTText = DamageLocals.GeneratedVMTText
local GetBool = DamageLocals.GetBool
local GetFloat = DamageLocals.GetFloat
local GetInt = DamageLocals.GetInt
local InstallRTXDamageRenderOverride = DamageLocals.InstallRTXDamageRenderOverride
local MAX_SUBMATERIALS = DamageLocals.MAX_SUBMATERIALS
local NL = DamageLocals.NL
local NormalizeMaterialPath = DamageLocals.NormalizeMaterialPath
local PrintGeneratedMaterialVMT = DamageLocals.PrintGeneratedMaterialVMT
local ProcessCompatibilityRefresh = DamageLocals.ProcessCompatibilityRefresh
local ProjectedTriangleCount = DamageLocals.ProjectedTriangleCount
local ProjectedTriangleUV = DamageLocals.ProjectedTriangleUV
local RTX = DamageLocals.RTX
local RestoreRTXDamageRenderOverride = DamageLocals.RestoreRTXDamageRenderOverride
local TileShiftRange = DamageLocals.TileShiftRange
local TransformUVCoordinates = DamageLocals.TransformUVCoordinates
local UnwrapUVTriangle = DamageLocals.UnwrapUVTriangle
local WriteBodygroupProbeBundle = DamageLocals.WriteBodygroupProbeBundle

local function QueueMaterialDamage( hit, damageResult )
	for _, materialRecord in ipairs( damageResult.materials ) do
		local submaterialIndex, originalPath, matchKind =
			FindSubmaterial( hit.entity, materialRecord.material )
		materialRecord.submaterialIndex = submaterialIndex
		materialRecord.originalPath = originalPath
		materialRecord.submaterialMatch = matchKind
		if submaterialIndex == nil then
			materialRecord.status = "no_submaterial"
			materialRecord.error = "mesh material was not found in Entity:GetMaterials()"
		elseif submaterialIndex < 0 or submaterialIndex >= MAX_SUBMATERIALS then
			materialRecord.status = "invalid_submaterial"
			materialRecord.error = "submaterial index is outside 0..31"
		else
			materialRecord.status = "queued"
			BBS.DamagePaintQueue[ #BBS.DamagePaintQueue + 1 ] = {
				hit = hit,
				entity = hit.entity,
				materialRecord = materialRecord,
				submaterialIndex = submaterialIndex,
				originalPath = originalPath,
			}
			damageResult.queuedMaterialCount = damageResult.queuedMaterialCount + 1
		end
	end
	if damageResult.queuedMaterialCount > 0 then
		damageResult.status = "paint_queued"
	else
		damageResult.status = "apply_unavailable"
	end
end

local function PrintDamageResult( hit )
	local damage = hit and hit.damageUV
	if not damage then
		BBS.Log( "  UV damage: no result" )
		return
	end
	if not damage.ok then
		BBS.Log( "  UV damage skipped: %s", damage.error or damage.status or "unknown" )
		return
	end
	BBS.Log( "  UV damage: %d eligible groups (%d explicit overrides), %d/%d eligible/total cached meshes; affected=%d meshes %d materials %d triangles %d unique UVs; apply=%s queued=%d applied=%d",
		#( damage.bodygroups or {} ), damage.overriddenBodygroupCount or 0,
		damage.hideableMeshCount or 0, damage.totalMeshCount or 0,
		damage.affectedMeshCount or 0,
		damage.affectedMaterialCount or 0, damage.triangleCount or 0,
		damage.uvCount or 0, tostring( damage.applyRequested ),
		damage.queuedMaterialCount or 0, damage.appliedMaterialCount or 0 )
	BBS.Log( "  UV timing: eligibility=%s %.2f ms ownership=%s directGroups=%d fallbackGroups=%d comparisons=%d UVbuild+dispatch=%.2f ms",
		damage.eligibilityCacheHit and "cache-hit" or "built",
		damage.eligibilityBuildMilliseconds or 0,
		tostring( damage.ownershipMode or "unknown" ),
		damage.directOwnershipBodygroupCount or 0,
		damage.comparisonBodygroupCount or 0,
		damage.comparisonCount or 0,
		damage.uvPipelineMilliseconds or 0 )
	BBS.Log( "  visual mesh surfaces: limit=%s encountered=%d solidLayers=%d passedExistingHoles=%d passedABTHidden=%d selected=%d damageableSelected=%d blockedDamageableMeshes=%d mode=%s occludersIncluded=%s",
		( damage.layerLimit or 0 ) == 0 and "unlimited"
			or tostring( damage.layerLimit ),
		damage.layerSurfaceCount or damage.layerCount or 0,
		damage.layerCount or 0, damage.passedExistingHoleCount or 0,
		damage.advancedBodygroupHiddenSurfaceCount or 0,
		damage.selectedLayerCount or 0,
		damage.selectedDamageableLayerCount or 0,
		damage.blockedDamageableMeshCount or 0,
		tostring( damage.layerOwnershipSource or "unknown" ),
		tostring( damage.layerOccludersIncluded ) )
	for _, layer in ipairs( damage.layers or {} ) do
		BBS.Log( "    surface=%d solidLayer=%s selected=%s damageable=%s throughHole=%s abtHidden=%s bodygroup=%s raySamples=%d/%d depth=%.3f..%.3f mesh=%s",
			layer.surfaceIndex or -1, tostring( layer.countedIndex or "open" ),
			tostring( layer.selected ),
			tostring( layer.damageable ),
			tostring( layer.passesExistingHole ),
			tostring( layer.advancedBodygroupToolHidden ),
			tostring( layer.bodygroupId ),
			layer.openRaySampleCount or 0, layer.raySampleCount or 0,
			layer.minimumDepth or 0, layer.maximumDepth or 0,
			tostring( layer.name ) )
	end
	if damage.compiledOwnershipError then
		BBS.Log( "  compiled bodypart ownership fallback: %s",
			tostring( damage.compiledOwnershipError ) )
	end
	if damage.nearestHideableMesh then
		local nearest = damage.nearestHideableMesh
		BBS.Log( "    nearest eligible mesh=%d material=%s bodygroups=[%s] distance=%.3f triangle=%s",
			nearest.meshIndex, nearest.material,
			table.concat( nearest.bodygroupNames or {}, "," ),
			nearest.distance or -1, tostring( nearest.triangleIndex ) )
	end
	local limit = GetBool( "bbs_damage_verbose_uv", false )
		and math.Clamp( GetInt( "bbs_damage_uv_console_limit", 24 ), 0, 128 ) or 0
	for _, meshRecord in ipairs( damage.meshes or {} ) do
		BBS.Log( "    mesh=%d layer=%s bodygroups=[%s] material=%s triangles=%d uniqueUVs=%d",
			meshRecord.meshIndex, tostring( meshRecord.layerIndex ),
			table.concat( meshRecord.bodygroupNames, "," ),
			meshRecord.material, #meshRecord.triangles, #meshRecord.uvs )
		for index = 1, math.min( #meshRecord.uvs, limit ) do
			local uv = meshRecord.uvs[ index ]
			BBS.Log( "      uv[%d]=[%.6f %.6f]", index, uv.u, uv.v )
		end
		if limit > 0 and #meshRecord.uvs > limit then
			BBS.Log( "      ... %d more unique UVs", #meshRecord.uvs - limit )
		end
	end
	for _, materialRecord in ipairs( damage.materials or {} ) do
		local mask = materialRecord.mask
		BBS.Log( "    material=%s slot=%s match=%s status=%s shader=%s source=%s inherited=%s dropped=%s",
			materialRecord.material, tostring( materialRecord.submaterialIndex ),
			tostring( materialRecord.submaterialMatch ), tostring( materialRecord.status ),
			mask and mask.originalShader or "<pending>",
			mask and mask.materialSource or "<pending>",
			mask and mask.copiedParameterCount or "<pending>",
			mask and mask.droppedParameterCount or "<pending>" )
	end
end

local function ProfiledPrintDamageResult( hit )
	local started = BBS.PerfBegin and BBS.PerfBegin( hit ) or nil
	PrintDamageResult( hit )
	if BBS.PerfEnd then BBS.PerfEnd( hit, "Debug console output", started ) end
end

hook.Add( "BBS.MeshQueryCompleted", "BBS.BuildHideableBodygroupUVSet", function( hit, query )
	local damageStarted = SysTime()
	local function FinishPerformance( status )
		if BBS.PerfFinish then BBS.PerfFinish( hit, status ) end
	end
	local targetEnabled, _, targetReason = BBS.IsDamageTargetEnabled( hit.entity )
	if not targetEnabled then
		hit.damageUV = { ok = false, status = "target_disabled",
			error = targetReason or "target type is disabled" }
		FinishPerformance( "target_disabled" )
		return
	end
	if BBS.IsModelDamageAllowed then
		local modelAllowed, modelReason = BBS.IsModelDamageAllowed( hit.model )
		if not modelAllowed then
			hit.damageUV = { ok = false, status = "model_filter_blocked",
				error = modelReason or "model excluded by damage filter" }
			FinishPerformance( "model_filter_blocked" )
			return
		end
	end
	if not GetBool( "bbs_damage_enabled", true ) then
		hit.damageUV = { ok = false, status = "disabled", error = "UV damage is disabled" }
		FinishPerformance( "damage_disabled" )
		return
	end
	if not query or not query.ok then
		hit.damageUV = { ok = false, status = "mesh_query_failed",
			error = query and query.error or "mesh query unavailable" }
		FinishPerformance( "mesh_query_failed" )
		return
	end
	local meshData = query.cacheKey and BBS.ModelMeshCache[ query.cacheKey ] or nil
	if not meshData or meshData == false then
		hit.damageUV = { ok = false, status = "mesh_cache_missing",
			error = "cached source mesh data is unavailable" }
		FinishPerformance( "mesh_cache_missing" )
		return
	end

	local eligibilityStarted = BBS.PerfBegin and BBS.PerfBegin( hit ) or nil
	local eligibility, eligibilityError, eligibilityCacheHit =
		BBS.GetHideableMeshAnalysis( hit.entity, meshData )
	if BBS.PerfEnd then BBS.PerfEnd( hit, "Bodygroup eligibility", eligibilityStarted ) end
	if not eligibility then
		hit.damageUV = { ok = false, status = "bodygroup_analysis_failed",
			error = eligibilityError }
		FinishPerformance( "bodygroup_analysis_failed" )
		return
	end
	if #eligibility.bodygroups == 0 then
		local errorMessage = ( eligibility.blockedBodygroupCount or 0 ) > 0
			and string.format( "%d blank-capable bodygroup(s) were excluded by the bodygroup blacklist",
				eligibility.blockedBodygroupCount )
			or "no runtime bodygroup option resolved to an empty/blank/unnamed submodel (run bbs_damage_probe_bodygroups)"
		hit.damageUV = { ok = false, status = "no_hideable_bodygroups",
			error = errorMessage,
			bodygroups = eligibility.bodygroups,
			inspectedBodygroups = eligibility.inspectedBodygroups,
			blockedBodygroupCount = eligibility.blockedBodygroupCount }
		local debugStarted = GetBool( "bbs_damage_dump_debug", false )
			and BBS.PerfBegin and BBS.PerfBegin( hit ) or nil
		WriteBodygroupProbeBundle( hit, hit.damageUV, "automatic_no_eligible_bodygroups" )
		if BBS.PerfEnd then
			BBS.PerfEnd( hit, "Debug capture + bundle I/O", debugStarted )
		end
		if GetBool( "bbs_debug_console", false ) then ProfiledPrintDamageResult( hit ) end
		FinishPerformance( "no_hideable_bodygroups" )
		return
	end

	local uvStarted = BBS.PerfBegin and BBS.PerfBegin( hit ) or nil
	local damage = BuildAffectedUVResult( hit, query, meshData, eligibility )
	if BBS.PerfEnd then BBS.PerfEnd( hit, "Affected UV selection", uvStarted ) end
	local bookkeepingStarted = BBS.PerfBegin and BBS.PerfBegin( hit ) or nil
	damage.eligibilityCacheHit = eligibilityCacheHit
	damage.eligibilityBuildMilliseconds = eligibilityCacheHit
		and 0 or ( eligibility.buildMilliseconds or 0 )
	local nearestHideable = nil
	for meshIndex, groupMap in pairs( eligibility.meshGroups ) do
		local meshNearest = query.probe and query.probe.meshNearest
			and query.probe.meshNearest[ meshIndex ] or nil
		if meshNearest and ( not nearestHideable
		or meshNearest.distanceSquared < nearestHideable.distanceSquared ) then
			nearestHideable = {
				meshIndex = meshIndex,
				material = meshNearest.material,
				triangleIndex = meshNearest.triangleIndex,
				distanceSquared = meshNearest.distanceSquared,
				distance = math.sqrt( meshNearest.distanceSquared ),
				position = meshNearest.position,
				bodygroupNames = BodygroupHelpers.SortedNames( groupMap ),
			}
		end
	end
	damage.nearestHideableMesh = nearestHideable
	damage.totalMeshCount = #meshData.meshes
	damage.comparisonCount = eligibility.comparisonCount
	damage.comparisonBodygroupCount = eligibility.comparisonBodygroupCount
	damage.failedComparisons = eligibility.failedComparisons
	damage.ambiguousFingerprints = eligibility.ambiguousFingerprints
	damage.overriddenBodygroupCount = eligibility.overriddenBodygroupCount or 0
	damage.unresolvedOverrideCount = eligibility.unresolvedOverrideCount or 0
	damage.ownershipMode = eligibility.ownershipMode
	damage.compiledOwnership = eligibility.compiledOwnership == true
	damage.compiledOwnershipError = eligibility.compiledOwnershipError
	damage.directOwnershipBodygroupCount =
		eligibility.directOwnershipBodygroupCount or 0
	damage.applyRequested = GetBool( "bbs_damage_apply_materials", true ) and not hit.synthetic
	damage.uvPipelineMilliseconds = ( SysTime() - damageStarted ) * 1000
	hit.damageUV = damage
	if BBS.PerfEnd then
		BBS.PerfEnd( hit, "UV result bookkeeping", bookkeepingStarted )
	end

	if damage.affectedMaterialCount == 0 then
		damage.status = "no_hideable_mesh_hit"
	elseif damage.applyRequested then
		local queueStarted = BBS.PerfBegin and BBS.PerfBegin( hit ) or nil
		QueueMaterialDamage( hit, damage )
		if BBS.PerfEnd then BBS.PerfEnd( hit, "Material queue dispatch", queueStarted ) end
	else
		damage.status = hit.synthetic and "synthetic_uv_only" or "uv_only"
	end
	if GetBool( "bbs_debug_console", false ) then ProfiledPrintDamageResult( hit ) end
	if damage.status ~= "paint_queued" then FinishPerformance( damage.status ) end
end )

-- RT source copying and pixel capture require a 2D render hook. Running this
-- queue in PreRender made surface/render operations silently leave the RT at
-- its clear color on some clients.
hook.Add( "HUDPaint", "BBS.PaintHideableBodygroupDamage", function()
	local job = BBS.DamagePaintQueue[ 1 ]
	if not job then
		local refresh = BBS.DamageCompatibilityRefreshQueue[ 1 ]
		if not refresh then return end
		if BBS.TryBeginHeavyFrame
		and not BBS.TryBeginHeavyFrame( "damage-compatibility-refresh" ) then
			return
		end
		local ok, finished, errorMessage = pcall(
			ProcessCompatibilityRefresh, refresh )
		if not ok then
			errorMessage = finished
			finished = true
		end
		if finished then
			table.remove( BBS.DamageCompatibilityRefreshQueue, 1 )
			FinishCompatibilityRefreshQueueRecord( refresh )
			if errorMessage and GetBool( "bbs_debug_console", false ) then
				BBS.Log( "compatible material refresh skipped: %s",
					tostring( errorMessage ) )
			end
		elseif #BBS.DamageCompatibilityRefreshQueue > 1 then
			-- A material editor may still be creating this source. Rotate the
			-- unresolved record so one slow dependency cannot block unrelated masks.
			table.remove( BBS.DamageCompatibilityRefreshQueue, 1 )
			BBS.DamageCompatibilityRefreshQueue[
				#BBS.DamageCompatibilityRefreshQueue + 1 ] = refresh
		end
		return
	end
	local targetEnabled, _, targetReason = BBS.IsDamageTargetEnabled( job.entity )
	if not targetEnabled then
		table.remove( BBS.DamagePaintQueue, 1 )
		RTX.ReleasePreparedHashOnWriteJob( job )
		job.materialRecord.status = "target_disabled"
		job.materialRecord.error = targetReason or "target type is disabled"
		if BBS.PerfFinish then BBS.PerfFinish( job.hit, "target_disabled" ) end
		return
	end
	if BBS.TryBeginHeavyFrame
	and not BBS.TryBeginHeavyFrame( "damage-paint" ) then return end
	if not job.paintThread then
		job.paintThread = coroutine.create( function()
			return ApplyPaintJob( job )
		end )
	end
	local budgetMilliseconds = math.Clamp(
		GetFloat( "bbs_damage_projection_budget_ms", 6.25 ), 0.25, 50 )
	job.paintDeadline = SysTime() + budgetMilliseconds / 1000
	local resumeStarted = SysTime()
	local ok, success, errorMessage = coroutine.resume( job.paintThread )
	local resumeMilliseconds = math.max(
		( SysTime() - resumeStarted ) * 1000, 0 )
	job.paintCPUMilliseconds = ( job.paintCPUMilliseconds or 0 )
		+ resumeMilliseconds
	job.paintMaximumSliceMilliseconds = math.max(
		job.paintMaximumSliceMilliseconds or 0, resumeMilliseconds )
	if ok and coroutine.status( job.paintThread ) ~= "dead" then
		if success == "compatibility_source_pending"
		and #BBS.DamagePaintQueue > 1 then
			-- Preserve the coroutine and its captured hit, but let ready paint jobs
			-- proceed while AME/ABT finishes publishing this source.
			table.remove( BBS.DamagePaintQueue, 1 )
			BBS.DamagePaintQueue[ #BBS.DamagePaintQueue + 1 ] = job
		end
		return
	end
	table.remove( BBS.DamagePaintQueue, 1 )
	if job.rtxHashOnWritePreparationActive then
		RTX.ReleasePreparedHashOnWriteJob( job,
			job.materialRecord and job.materialRecord.mask or nil )
	end
	if BBS.PerfAddMilliseconds then
		local residual = math.max( ( job.paintCPUMilliseconds or 0 )
			- ( job.performanceAccountedMilliseconds or 0 ), 0 )
		BBS.PerfAddMilliseconds( job.hit, "Material apply overhead", residual )
	end
	if not ok then
		errorMessage = success
		success = false
	end
	local outputEnabled = not success or GetBool( "bbs_debug_console", false )
	local outputStarted = outputEnabled and BBS.PerfBegin
		and BBS.PerfBegin( job.hit ) or nil
	if not success then
		job.materialRecord.status = "apply_failed"
		job.materialRecord.error = tostring( errorMessage or "unknown paint error" )
		BBS.Log( "  UV material apply failed for %s: %s",
			job.materialRecord.material, job.materialRecord.error )
	elseif job.materialRecord.status == "no_projected_coverage" then
		if GetBool( "bbs_debug_console", false ) then
			BBS.Log( "  UV material skipped: material=%s slot=%d had no exact irregular-hull coverage",
				job.materialRecord.material, job.submaterialIndex )
		end
	elseif GetBool( "bbs_debug_console", false ) then
		local paint = job.materialRecord.mask.lastPaintDiagnostics or {}
		local damageState = BBS.DamageStates[ job.entity ]
		BBS.Log( "  UV material applied: material=%s slot=%d binding=%s rtxReason=%s sourceTriangles=%d projectedTriangles=%d rt=%s(%dx%d) source=%s ame=%s ameMaterial=%s abt=%s abtMaterial=%s signature=%s shader=%s inherited=%d dropped=%d alphatest=1 reference=%s alphaParam=%s nocull=%s forcedNoCull=%s base=%s preserveAlpha=%s alphaInit=%s vtfAlpha=%s vtfFormat=%s vtfFlags=0x%08X expand=%.1f feather=%.1f blurPasses=%d seamUnwrap=%s seamTriangles=%d",
			job.materialRecord.material, job.submaterialIndex,
			job.materialRecord.mask.submaterialOverrideApplied
				and ( job.materialRecord.mask.rtxDirectOverride
					and "SetSubMaterial+RTX-direct" or "SetSubMaterial" )
				or "editor-compatible RenderOverride",
			tostring( job.materialRecord.mask.rtxDirectOverrideReason ),
			#job.materialRecord.triangles,
			job.materialRecord.projectedTriangleCount or 0,
			job.materialRecord.mask.renderTargetName,
			job.materialRecord.mask.width, job.materialRecord.mask.height,
			job.materialRecord.mask.materialSource,
			tostring( job.materialRecord.mask.advancedMaterialEditor ),
			tostring( job.materialRecord.mask.advancedMaterialEditorMaterialName ),
			tostring( job.materialRecord.mask.advancedBodygroupTool ),
			tostring( job.materialRecord.mask.advancedBodygroupToolMaterialName ),
			tostring( job.materialRecord.mask.editedSourceSignature ),
			job.materialRecord.mask.originalShader,
			job.materialRecord.mask.copiedParameterCount,
			job.materialRecord.mask.droppedParameterCount,
			tostring( job.materialRecord.mask.alphaTestReference ),
			job.materialRecord.mask.alphaParameter == nil and "<absent>"
				or tostring( job.materialRecord.mask.alphaParameter ),
			tostring( job.materialRecord.mask.cloneParameters[ "$nocull" ] ),
			tostring( job.materialRecord.mask.forceNoCull ),
			tostring( job.materialRecord.mask.baseTextureName ),
			tostring( job.materialRecord.mask.preserveSourceAlpha ),
			tostring( job.materialRecord.mask.alphaInitialization ),
			tostring( job.materialRecord.mask.vtfMetadata
				and job.materialRecord.mask.vtfMetadata.hasAlpha ),
			tostring( job.materialRecord.mask.vtfMetadata
				and job.materialRecord.mask.vtfMetadata.imageFormat ),
			job.materialRecord.mask.vtfMetadata
				and job.materialRecord.mask.vtfMetadata.flags or 0,
			paint.expansion or 0, paint.feather or 0,
			paint.blurPasses or 0, tostring( paint.unwrapSeams ),
			paint.seamTriangleCount or 0 )
		if job.materialRecord.mask.rtxRefreshAttempted then
			BBS.Log( "  RTX refresh: success=%s count=%d %.2f ms cachePreserved=%s rebind=%s recompute=%s tracker=%s pipelineSkipped=%s hashOnWrite=%s previous=%s set=%s effective=%s restorePending=%s hashes=%s->%s ommProtected=%s ommHashes=%s renderFailures=%d lastDrawFailed=%s boundMasks=%s",
				tostring( job.materialRecord.mask.rtxRefreshSucceeded ),
				job.materialRecord.mask.rtxRefreshCount or 0,
				job.materialRecord.mask.rtxRefreshMilliseconds or 0,
				tostring( job.materialRecord.mask.rtxCacheInvalidationSkipped ),
				tostring( job.materialRecord.mask.rtxTextureRebindSucceeded ),
				tostring( job.materialRecord.mask.rtxMaterialRecomputeSucceeded ),
				tostring( job.materialRecord.mask.rtxTrackerSucceeded ),
				tostring( job.materialRecord.mask.rtxPipelineProcessSkipped ),
				tostring( job.materialRecord.mask.rtxHashOnWriteEnabledForPaint ),
				tostring( job.materialRecord.mask.rtxHashOnWritePreviousValue ),
				tostring( job.materialRecord.mask.rtxHashOnWriteSetSucceeded ),
				tostring( job.materialRecord.mask.rtxHashOnWriteEffectiveValue ),
				tostring( job.materialRecord.mask.rtxHashOnWriteRestorePending ),
				tostring( job.materialRecord.mask.rtxTextureHashesBefore ),
				tostring( job.materialRecord.mask.rtxTextureHashesAfter ),
				tostring( job.materialRecord.mask.rtxOMMProtectionSucceeded ),
				tostring( job.materialRecord.mask.rtxOMMProtectionInputHashes ),
				damageState and damageState.rtxRenderOverrideFailureCount or 0,
				tostring( damageState and damageState.rtxRenderOverrideLastDrawFailed ),
				tostring( damageState and damageState.rtxLastBoundMaskCount ) )
		end
		BBS.Log( "  paint timing: projection=%.2f ms raster=%.2f ms blur=%.2f ms alpha=%.2f ms totalPaint=%.2f ms cells=%d boundary=%d depth=%d/%d budgetLimited=%s bound=%d coarse=%s retries=%d localBounds=%s local/globalAngleCells=%d/%d missedSource=%d capped=%s rasterMode=%s polygons=%d primitives=%d batches=%d; total hit-to-apply %.2f ms; sharedCoverage=%s",
			paint.projectionMilliseconds or 0,
			paint.rasterMilliseconds or 0, paint.blurMilliseconds or 0,
			paint.alphaCompositeMilliseconds or 0,
			paint.paintMilliseconds or 0,
			paint.projectionVisitedCellCount or 0,
			paint.projectionBoundaryCellCount or 0,
			paint.projectionMaximumDepthReached or 0,
			paint.projectionRequestedDepth or paint.projectionDepth or 0,
			tostring( paint.projectionBudgetLimited ),
			paint.projectionConservativeUpperBound or 0,
			tostring( paint.projectionCoarseTerminal ),
			paint.projectionRetryCount or 0,
			tostring( paint.projectionLocalBounds ),
			paint.projectionAngularBoundCellCount or 0,
			paint.projectionGlobalAngularBoundCellCount or 0,
			paint.projectionMissedSourceTriangleCount or 0,
			tostring( paint.projectionCapped ),
			tostring( paint.rasterMode ), paint.rasterPolygonCount or 0,
			paint.rasterPrimitiveCount or 0, paint.rasterBatchCount or 0,
			job.hit.pipelineStarted and ( SysTime() - job.hit.pipelineStarted ) * 1000 or 0,
			tostring( job.materialRecord.mask.coverageTargetName ) )
		BBS.Log( "  projection scheduler: cpu=%.2f ms wall=%.2f ms yields=%d maxSlice=%.2f ms budget=%.2f ms/frame scratch=%dx%d persistent=%dx%d coverageCommit=%.2f ms paintJobMaxSlice=%.2f ms",
			paint.projectionMilliseconds or 0,
			paint.projectionWallMilliseconds or paint.projectionMilliseconds or 0,
			paint.projectionYieldCount or 0,
			paint.projectionMaximumSliceMilliseconds or 0,
			GetFloat( "bbs_damage_projection_budget_ms", 6.25 ),
			paint.coverageWidth or job.materialRecord.mask.width,
			paint.coverageHeight or job.materialRecord.mask.height,
			job.materialRecord.mask.width, job.materialRecord.mask.height,
			paint.coverageCommitMilliseconds or 0,
			job.paintMaximumSliceMilliseconds or 0 )
	end
	if outputEnabled and BBS.PerfEnd then
		BBS.PerfEnd( job.hit, "Debug console output", outputStarted )
	end

	local damage = job.hit.damageUV
	local finishedMaterialCount = 0
	for _, materialRecord in ipairs( damage and damage.materials or {} ) do
		if materialRecord.status == "applied"
		or materialRecord.status == "apply_failed"
		or materialRecord.status == "no_submaterial"
		or materialRecord.status == "invalid_submaterial"
		or materialRecord.status == "no_projected_coverage" then
			finishedMaterialCount = finishedMaterialCount + 1
		end
	end
	if damage and finishedMaterialCount >= damage.affectedMaterialCount then
		local failureCount = 0
		for _, materialRecord in ipairs( damage.materials or {} ) do
			if materialRecord.status == "apply_failed"
			or materialRecord.status == "no_submaterial"
			or materialRecord.status == "invalid_submaterial" then
				failureCount = failureCount + 1
			end
		end
		damage.status = damage.appliedMaterialCount > 0 and "applied"
			or failureCount > 0 and "apply_failed" or "no_projected_coverage"
		if BBS.PerfFinish then BBS.PerfFinish( job.hit, damage.status ) end
	end
end )

function BBS.GetDamageHUDStatus( hit )
	local damage = hit and hit.damageUV
	if not damage then return NL("UV damage: waiting for mesh analysis"), COLOR_PENDING end
	if not damage.ok then return NL("UV damage: ") .. tostring( damage.error or damage.status ), COLOR_SKIP end
	if damage.status == "paint_queued" then
		return string.format( NL("UV damage: %d meshes / %d materials / %d UVs | paint queue %d"),
			damage.affectedMeshCount, damage.affectedMaterialCount,
			damage.uvCount, #BBS.DamagePaintQueue ), COLOR_PENDING
	end
	if damage.status == "applied" then
		return string.format( NL("UV damage: %d material override(s) applied from %d triangles"),
			damage.appliedMaterialCount, damage.triangleCount ), COLOR_OK
	end
	if damage.status == "no_hideable_mesh_hit" then
		local nearest = damage.nearestHideableMesh
		if nearest then
			return string.format( NL("UV damage: no eligible bodygroup touch; nearest %s mesh is %.3f units away"),
				nearest.material, nearest.distance ), COLOR_SKIP
		end
		return NL("UV damage: removal hull did not touch a proven eligible-bodygroup mesh"), COLOR_SKIP
	end
	if damage.status == "no_projected_coverage" then
		return NL("UV damage: broad-phase mesh candidates had no exact irregular-hole coverage"),
			COLOR_SKIP
	end
	if damage.status == "apply_unavailable" then
		return NL("UV damage: affected materials could not be mapped to submaterial slots"), COLOR_ERROR
	end
	if damage.status == "apply_failed" then return NL("UV damage: material application failed"), COLOR_ERROR end
	return string.format( NL("UV damage: %d meshes / %d materials / %d unique UVs (%s)"),
		damage.affectedMeshCount, damage.affectedMaterialCount,
		damage.uvCount, damage.status ), COLOR_OK
end

local function DrawPreviewTriangle( coordinates, x, y, width, height,
	triangleIndex )
	local firstCoordinateU, firstCoordinateV = triangleIndex
		and ProjectedTriangleUV( coordinates, triangleIndex, 1 )
		or ProjectedTriangleUV( coordinates, 1 )
	local secondCoordinateU, secondCoordinateV = triangleIndex
		and ProjectedTriangleUV( coordinates, triangleIndex, 2 )
		or ProjectedTriangleUV( coordinates, 2 )
	local thirdCoordinateU, thirdCoordinateV = triangleIndex
		and ProjectedTriangleUV( coordinates, triangleIndex, 3 )
		or ProjectedTriangleUV( coordinates, 3 )
	if not isnumber( firstCoordinateU ) or not isnumber( firstCoordinateV )
	or not isnumber( secondCoordinateU ) or not isnumber( secondCoordinateV )
	or not isnumber( thirdCoordinateU ) or not isnumber( thirdCoordinateV ) then return end
	local minimumU = math.min( firstCoordinateU, secondCoordinateU, thirdCoordinateU )
	local maximumU = math.max( firstCoordinateU, secondCoordinateU, thirdCoordinateU )
	local minimumV = math.min( firstCoordinateV, secondCoordinateV, thirdCoordinateV )
	local maximumV = math.max( firstCoordinateV, secondCoordinateV, thirdCoordinateV )
	local firstU, lastU = TileShiftRange( minimumU, maximumU )
	local firstV, lastV = TileShiftRange( minimumV, maximumV )
	for shiftU = firstU, lastU do
		for shiftV = firstV, lastV do
			local firstX = x + ( firstCoordinateU + shiftU ) * width
			local firstY = y + ( firstCoordinateV + shiftV ) * height
			local secondX = x + ( secondCoordinateU + shiftU ) * width
			local secondY = y + ( secondCoordinateV + shiftV ) * height
			local thirdX = x + ( thirdCoordinateU + shiftU ) * width
			local thirdY = y + ( thirdCoordinateV + shiftV ) * height
			surface.DrawLine( firstX, firstY, secondX, secondY )
			surface.DrawLine( secondX, secondY, thirdX, thirdY )
			surface.DrawLine( thirdX, thirdY, firstX, firstY )
		end
	end
end

local function DrawPreviewCheckerboard( x, y, width, height )
	local cell = 12
	for row = 0, math.ceil( height / cell ) - 1 do
		for column = 0, math.ceil( width / cell ) - 1 do
			local bright = ( row + column ) % 2 == 0
			surface.SetDrawColor( bright and 105 or 62, bright and 105 or 62,
				bright and 110 or 67, 255 )
			surface.DrawRect( x + column * cell, y + row * cell,
				math.min( cell, width - column * cell ),
				math.min( cell, height - row * cell ) )
		end
	end
end

local function DrawUVOutline( materialRecord, x, y, width, height )
	render.SetScissorRect( x, y, x + width, y + height, true )
	surface.SetDrawColor( 40, 235, 255, 240 )
	if materialRecord.projectedTriangles then
		local projected = materialRecord.projectedTriangles
		for triangleIndex = 1, ProjectedTriangleCount( projected ) do
			DrawPreviewTriangle(
				projected, x, y, width, height, triangleIndex )
		end
	else
		for _, triangle in ipairs( materialRecord.triangles or {} ) do
			local transformed = TransformUVCoordinates( triangle.uv,
				materialRecord.mask and materialRecord.mask.baseTextureTransform )
			transformed = UnwrapUVTriangle( transformed,
				GetBool( "bbs_damage_uv_unwrap_seams", true ) )
			DrawPreviewTriangle( transformed, x, y, width, height )
		end
	end
	render.SetScissorRect( 0, 0, 0, 0, false )
end

local function FitPreviewRectangle( x, y, cellSize, textureWidth, textureHeight )
	textureWidth = math.max( textureWidth or 1, 1 )
	textureHeight = math.max( textureHeight or 1, 1 )
	local aspect = textureWidth / textureHeight
	local width, height
	if aspect >= 1 then
		width = cellSize
		height = math.max( math.floor( cellSize / aspect + 0.5 ), 1 )
	else
		height = cellSize
		width = math.max( math.floor( cellSize * aspect + 0.5 ), 1 )
	end
	return x + math.floor( ( cellSize - width ) * 0.5 ),
		y + math.floor( ( cellSize - height ) * 0.5 ), width, height
end

hook.Add( "HUDPaint", "BBS.DrawAffectedUVPreview", function()
	if not GetBool( "bbs_damage_uv_preview", false ) then return end
	local hit = BBS.LastHit
	local damage = hit and hit.damageUV
	local materialRecord = damage and damage.materials and damage.materials[ 1 ]
	if not materialRecord then return end
	local performanceStarted = BBS.PerfBeginBackground
		and BBS.PerfBeginBackground() or nil

	local size = 160
	local gap = 8
	local width = size * 4 + gap * 3
	local x = ScrW() - width - 24
	local y = 24
	local textureY = y + 20
	draw.RoundedBox( 6, x - 8, y - 8, width + 16, size + 74,
		Color( 10, 12, 16, 230 ) )
	local mask = materialRecord.mask
	if mask then EnsureDamagePreviewMaterials( mask ) end
	local panels = {
		{ label = NL("Original RGB"), material = mask and mask.originalPreviewMaterial },
		{ label = NL("Edited + alpha"), material = mask and mask.previewMaterial, uv = true },
		{ label = NL("Edited RGB only"), material = mask and mask.rgbPreviewMaterial, uv = true },
		{ label = NL("Last hit coverage"), material = mask and mask.coveragePreviewMaterial },
	}
	for panelIndex, panel in ipairs( panels ) do
		local panelX = x + ( panelIndex - 1 ) * ( size + gap )
		local drawX, drawY, drawWidth, drawHeight = FitPreviewRectangle(
			panelX, textureY, size,
			mask and mask.width or size, mask and mask.height or size )
		draw.SimpleText( panel.label, "DermaDefaultBold", panelX, y,
			Color( 225, 230, 238 ), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
		DrawPreviewCheckerboard( drawX, drawY, drawWidth, drawHeight )
		if panel.material then
			surface.SetMaterial( panel.material )
			surface.SetDrawColor( 255, 255, 255, 255 )
			surface.DrawTexturedRect( drawX, drawY, drawWidth, drawHeight )
		end
		if panel.uv then
			DrawUVOutline( materialRecord, drawX, drawY, drawWidth, drawHeight )
		end
	end

	local paint = mask and mask.lastPaintDiagnostics or {}
	draw.SimpleText( string.format( NL("%s | %d source / %d projected tris | %d UVs | expand=%.1f feather=%.1f passes=%d seams=%d"),
		materialRecord.material, #materialRecord.triangles,
		materialRecord.projectedTriangleCount or 0, #materialRecord.uvs,
		paint.expansion or 0, paint.feather or 0, paint.blurPasses or 0,
		paint.seamTriangleCount or 0 ),
		"DermaDefaultBold", x, textureY + size + 7, Color( 225, 230, 238 ),
		TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
	if mask and mask.lastDebugFolder then
		draw.SimpleText( NL("dump: data/") .. mask.lastDebugFolder,
			"DermaDefault", x, textureY + size + 24, Color( 170, 185, 205 ),
			TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
	end
	if BBS.PerfEndBackground then
		BBS.PerfEndBackground( "Frame: texture inspector", performanceStarted )
	end
end )

local function RestoreDamageState( entity, state )
	if not IsValid( entity ) then return end
	RestoreRTXDamageRenderOverride( entity, state )
	local refreshAdvancedMaterialEditor = false
	for submaterialIndex, mask in pairs( state.masks or {} ) do
		if mask.submaterialOverrideApplied ~= false then
			entity:SetSubMaterial( submaterialIndex,
				mask.previousOverride ~= "" and mask.previousOverride or nil )
		end
		refreshAdvancedMaterialEditor = refreshAdvancedMaterialEditor
			or mask.advancedMaterialEditor == true
	end
	if refreshAdvancedMaterialEditor then
		-- Let BBS's caller finish removing/transferring its state before AME
		-- recomputes client-owned previews. This also handles AME rule edits that
		-- occurred while the damage material was active.
		timer.Simple( 0, function()
			if not IsValid( entity ) then return end
			local advmat = _G.AdvMat
			local apply = istable( advmat ) and advmat.Apply or nil
			if istable( apply ) and isfunction( apply.Refresh ) then
				pcall( apply.Refresh, entity )
			end
		end )
	end
end

local function EntityHasPendingDamageWork( entity )
	if not IsValid( entity ) then return false end
	if BBS.PendingHitBursts and BBS.PendingHitBursts[ entity ] then return true end
	for _, record in ipairs( BBS.HitDispatchQueue or {} ) do
		if record.entity == entity then return true end
	end
	for _, deferred in ipairs( BBS.DeferredHitMeshQueue or {} ) do
		if deferred.hit and deferred.hit.entity == entity then return true end
	end
	for _, query in ipairs( BBS.MeshQueryQueue or {} ) do
		if query.hit and query.hit.entity == entity then return true end
	end
	for _, job in ipairs( BBS.DamagePaintQueue or {} ) do
		if job.entity == entity then return true end
	end
	for _, refresh in ipairs( BBS.DamageCompatibilityRefreshQueue or {} ) do
		if refresh.entity == entity then return true end
	end
	return false
end

local function QueueDeathDamageTransfer( serial, sourceIndex, ragdollIndex,
	expectedModel )
	if sourceIndex <= 0 or ragdollIndex <= 0 then return end
	local existing = BBS.PendingDeathDamageTransfers[ ragdollIndex ]
	if existing and existing.serial == serial then return end
	local now = SysTime()
	BBS.PendingDeathDamageTransfers[ ragdollIndex ] = {
		serial = serial,
		sourceIndex = sourceIndex,
		ragdollIndex = ragdollIndex,
		expectedModel = NormalizeMaterialPath( expectedModel ),
		createdAt = now,
	}
end

local function ResolveTransferSource( transfer )
	local source = Entity( transfer.sourceIndex )
	if IsValid( source ) then
		local kind = BBS.GetDamageTargetKind( source )
		local sourceModel = NormalizeMaterialPath( source:GetModel() or "" )
		if ( kind == "player" or kind == "npc" )
		and ( transfer.expectedModel == ""
			or sourceModel == transfer.expectedModel ) then
			local state = BBS.DamageStates[ source ]
			if state then return source, state, false end
			return source, nil, false
		end
	end

	local orphan = BBS.OrphanedDamageStates[ transfer.sourceIndex ]
	if not orphan then return nil, nil, false end
	if transfer.expectedModel ~= "" and orphan.model ~= transfer.expectedModel then
		return nil, nil, false
	end
	return nil, orphan.state, true
end

local function TransferDamageStateToDeathRagdoll( transfer )
	local ragdoll = Entity( transfer.ragdollIndex )
	if not IsValid( ragdoll ) or ragdoll:GetClass() ~= "prop_ragdoll" then
		return false, "waiting for death ragdoll", false
	end
	local ragdollModel = NormalizeMaterialPath( ragdoll:GetModel() or "" )
	if transfer.expectedModel ~= "" and ragdollModel ~= transfer.expectedModel then
		return false, "death ragdoll model does not match", true
	end

	local source, state, orphaned = ResolveTransferSource( transfer )
	if not state then
		if source and EntityHasPendingDamageWork( source ) then
			return false, "waiting for source damage state", false
		end
		return false, "source has no transferable damage state", true
	end
	if source and EntityHasPendingDamageWork( source ) then
		return false, "waiting for final living-target damage work", false
	end

	local ragdollMaterials = ragdoll:GetMaterials() or {}
	local compatibleMasks = {}
	local compatibleCount = 0
	for submaterialIndex, mask in pairs( state.masks or {} ) do
		local corpsePath = NormalizeMaterialPath(
			ragdollMaterials[ submaterialIndex + 1 ] or "" )
		if corpsePath ~= ""
		and corpsePath == NormalizeMaterialPath( mask.originalPath ) then
			compatibleMasks[ submaterialIndex ] = mask
			compatibleCount = compatibleCount + 1
		end
	end
	if compatibleCount == 0 then
		return false, "no compatible damaged material slots on death ragdoll", true
	end

	-- Move ownership of the render targets. Sharing them with the player would
	-- make a later life repaint the corpse, while copying a full 2K/4K target at
	-- death would add a large hitch.
	if source and BBS.DamageStates[ source ] == state then
		RestoreDamageState( source, state )
		BBS.DamageStates[ source ] = nil
	else
		state.rtxRenderOverrideInstalled = false
		state.rtxRenderOverride = nil
		state.previousRenderOverride = nil
	end
	if orphaned then BBS.OrphanedDamageStates[ transfer.sourceIndex ] = nil end

	local displaced = BBS.DamageStates[ ragdoll ]
	if displaced and displaced ~= state then RestoreDamageState( ragdoll, displaced ) end
	state.entity = ragdoll
	state.model = ragdollModel
	state.masks = compatibleMasks
	state.deathTransferSerial = transfer.serial
	state.deathTransferSourceIndex = transfer.sourceIndex
	BBS.DamageStates[ ragdoll ] = state

	local installRTX = false
	for submaterialIndex, mask in pairs( compatibleMasks ) do
		mask.entity = ragdoll
		mask.previousOverride = ragdoll:GetSubMaterial( submaterialIndex ) or ""
		mask.compatibilitySourceSnapshot = mask.directMaterialOwnership == true
		if mask.overrideApplied then
			if mask.directMaterialOwnership then
				mask.submaterialOverrideApplied = false
			else
				ragdoll:SetSubMaterial( submaterialIndex,
					"!" .. mask.materialName )
				mask.submaterialOverrideApplied = true
			end
			installRTX = true
		end
	end
	if installRTX then InstallRTXDamageRenderOverride( ragdoll, state ) end
	if GetBool( "bbs_debug_console", false ) then
		BBS.Log( "preserved %d damaged material mask(s) on death ragdoll ent=%d from ent=%d",
			compatibleCount, ragdoll:EntIndex(), transfer.sourceIndex )
	end
	return true
end

net.Receive( BBS.NET_TRANSFER_DEATH_DAMAGE, function()
	QueueDeathDamageTransfer( net.ReadUInt( 16 ), net.ReadUInt( 16 ),
		net.ReadUInt( 16 ), net.ReadString() )
end )

hook.Add( "OnEntityCreated", "BBS.DiscoverDeathDamageTransfer", function( entity )
	if not IsValid( entity ) or entity:GetClass() ~= "prop_ragdoll" then return end
	-- Networked transfer metadata can arrive many frames later on a slow client.
	-- The weak-key table cleans itself when the ragdoll disappears, so readiness
	-- rather than elapsed wall time determines this record's lifetime.
	BBS.PendingDeathRagdollDiscovery[ entity ] = true
end )

hook.Add( "Think", "BBS.TransferDeathDamage", function()
	local now = SysTime()
	for ragdoll in pairs( BBS.PendingDeathRagdollDiscovery ) do
		if not IsValid( ragdoll ) then
			BBS.PendingDeathRagdollDiscovery[ ragdoll ] = nil
		else
			local sourceIndex = ragdoll:GetNW2Int(
				"BBS.DamageSourceEntIndex", -1 )
			if sourceIndex > 0 then
				QueueDeathDamageTransfer(
					ragdoll:GetNW2Int( "BBS.DamageTransferSerial", 0 ),
					sourceIndex, ragdoll:EntIndex(),
					ragdoll:GetNW2String( "BBS.DamageSourceModel", "" ) )
				BBS.PendingDeathRagdollDiscovery[ ragdoll ] = nil
			end
		end
	end

	for ragdollIndex, transfer in pairs( BBS.PendingDeathDamageTransfers ) do
		local transferred, reason, terminal =
			TransferDamageStateToDeathRagdoll( transfer )
		if transferred or terminal then
			if not transferred and GetBool( "bbs_debug_console", false ) then
				BBS.Log( "death damage transfer rejected for ragdoll ent=%d: %s",
					ragdollIndex, tostring( reason ) )
			end
			BBS.PendingDeathDamageTransfers[ ragdollIndex ] = nil
		end
	end

	for sourceIndex, orphan in pairs( BBS.OrphanedDamageStates ) do
		local referenced = false
		for _, transfer in pairs( BBS.PendingDeathDamageTransfers ) do
			if transfer.sourceIndex == sourceIndex then
				referenced = true
				break
			end
		end
		-- Never expire a state while a real transfer is waiting on slow pending
		-- paint work. Unreferenced states are only leak protection for servers that
		-- never create or network a corresponding death ragdoll.
		if not referenced
		and now - ( orphan.createdAt or now ) >= 120 then
			BBS.OrphanedDamageStates[ sourceIndex ] = nil
		end
	end
end )

function BBS.ClearAllDamage()
	local count = 0
	for entity, state in pairs( BBS.DamageStates ) do
		if IsValid( entity ) then
			RestoreDamageState( entity, state )
			count = count + 1
		end
	end
	for _, job in ipairs( BBS.DamagePaintQueue ) do
		RTX.ReleasePreparedHashOnWriteJob( job,
			job.materialRecord and job.materialRecord.mask or nil )
	end
	BBS.DamageStates = {}
	BBS.DamagePaintQueue = {}
	BBS.DamageCompatibilityRefreshQueue = {}
	BBS.DamageCompatibilityRefreshQueued =
		setmetatable( {}, { __mode = "k" } )
	BBS.RTXDamageProbeQueue = {}
	BBS.OrphanedDamageStates = {}
	BBS.PendingDeathDamageTransfers = {}
	BBS.PendingDeathRagdollDiscovery = setmetatable( {}, { __mode = "k" } )
	for _, hit in ipairs( BBS.DebugHits or {} ) do hit.damageUV = nil end
	return count
end

cvars.AddChangeCallback( "bbs_damage_layer_limit", function( _, oldValue, newValue )
	if ( tonumber( oldValue ) or 0 ) > 0
	or ( tonumber( newValue ) or 0 ) <= 0 then return end
	-- Infinite mode intentionally skips the CPU hole-history raster. There is no
	-- accurate RT readback path for reconstructing that history later, so clear
	-- old visual masks once when entering finite-layer mode rather than allowing
	-- visible holes to become false occluders.
	if next( BBS.DamageStates or {} ) ~= nil then
		local count = BBS.ClearAllDamage()
		if GetBool( "bbs_debug_console", false ) then
			BBS.Log( "cleared %d damaged entities while enabling finite layer tracking",
				count )
		end
	end
end, "BBS.ResetInfiniteDamageForFiniteLayers" )

function BBS.ClearEntityDamage( entity )
	local state = BBS.DamageStates[ entity ]
	if not state then return false end
	if IsValid( entity ) then RestoreDamageState( entity, state ) end
	for _, mask in pairs( state.masks or {} ) do
		BBS.RTXDamageProbeQueue[ mask ] = nil
	end
	BBS.DamageStates[ entity ] = nil
	for index = #BBS.DamagePaintQueue, 1, -1 do
		if BBS.DamagePaintQueue[ index ].entity == entity then
			RTX.ReleasePreparedHashOnWriteJob(
				BBS.DamagePaintQueue[ index ],
				BBS.DamagePaintQueue[ index ].materialRecord
					and BBS.DamagePaintQueue[ index ].materialRecord.mask or nil )
			table.remove( BBS.DamagePaintQueue, index )
		end
	end
	for index = #BBS.DamageCompatibilityRefreshQueue, 1, -1 do
		if BBS.DamageCompatibilityRefreshQueue[ index ].entity == entity then
			table.remove( BBS.DamageCompatibilityRefreshQueue, index )
		end
	end
	BBS.DamageCompatibilityRefreshQueued[ entity ] = nil
	return true
end

local function ClearDamageTargetKind( targetKind )
	local clear = {}
	for entity in pairs( BBS.DamageStates ) do
		if not IsValid( entity )
		or BBS.GetDamageTargetKind( entity ) == targetKind then
			clear[ #clear + 1 ] = entity
		end
	end
	for _, entity in ipairs( clear ) do BBS.ClearEntityDamage( entity ) end
	if BBS.ClearPendingHitWork then BBS.ClearPendingHitWork( targetKind ) end
end

-- Remove the pre-0.16.1 auto-refresh survivor which deliberately erased a
-- player's masks at death. Death masks are now handed to the server ragdoll.
hook.Remove( "Think", "BBS.ClearDeadPlayerDamage" )

local function UpdateDamageMaskNoCull( mask, forceNoCull )
	if not mask or not mask.material then return end
	local inherited = mask.inheritedNoCullParameter
	local desired = forceNoCull and 1 or ( tonumber( inherited ) or 0 )
	local ok = pcall( mask.material.SetInt, mask.material, "$nocull", desired )
	if ok and isfunction( mask.material.Recompute ) then
		pcall( mask.material.Recompute, mask.material )
	end
	mask.forceNoCull = forceNoCull
	if forceNoCull then
		mask.cloneParameters[ "$nocull" ] = "1"
	else
		mask.cloneParameters[ "$nocull" ] = inherited
	end
	if mask.generatedVMT then
		mask.generatedVMT = GeneratedVMTText(
			mask.originalShader, mask.cloneParameters )
	end
end

cvars.AddChangeCallback( "bbs_damage_force_nocull", function( _, _, value )
	local enabled = tonumber( value ) ~= 0
	timer.Simple( 0, function()
		for _, state in pairs( BBS.DamageStates ) do
			for _, mask in pairs( state.masks or {} ) do
				UpdateDamageMaskNoCull( mask, enabled )
			end
		end
	end )
end, "BBS.UpdateDamageMaterialNoCull" )

cvars.AddChangeCallback( "bbs_enabled", function( _, _, value )
	if tonumber( value ) == 0 then
		BBS.ClearAllDamage()
		if BBS.CancelBackgroundMeshWork then
			BBS.CancelBackgroundMeshWork( "addon was disabled" )
		end
		if BBS.ClearPendingHitWork then BBS.ClearPendingHitWork() end
	end
end, "BBS.ClearDamageWhenDisabled" )

cvars.AddChangeCallback( "bbs_damage_living_players", function( _, _, value )
	if tonumber( value ) == 0 then ClearDamageTargetKind( "player" ) end
end, "BBS.ClearLivingPlayerDamageWhenDisabled" )

cvars.AddChangeCallback( "bbs_damage_living_npcs", function( _, _, value )
	if tonumber( value ) == 0 then ClearDamageTargetKind( "npc" ) end
end, "BBS.ClearLivingNPCDamageWhenDisabled" )

hook.Add( "EntityRemoved", "BBS.RemoveDamageState", function( entity, fullUpdate )
	local state = BBS.DamageStates[ entity ]
	if state and not fullUpdate and BBS.IsLivingDamageTarget( entity ) then
		-- NPC entities usually disappear before their death-ragdoll network
		-- message resolves. Keep only the small state table/resource references
		-- briefly, keyed by the original EntIndex, then validate model/material
		-- slots before attaching them to any ragdoll.
		BBS.OrphanedDamageStates[ entity:EntIndex() ] = {
			state = state,
			model = NormalizeMaterialPath( entity:GetModel() or state.model or "" ),
			createdAt = SysTime(),
		}
	end
	for _, mask in pairs( state and state.masks or {} ) do
		BBS.RTXDamageProbeQueue[ mask ] = nil
	end
	BBS.DamageStates[ entity ] = nil
	BBS.PendingDeathRagdollDiscovery[ entity ] = nil
	BBS.PendingDeathDamageTransfers[ entity:EntIndex() ] = nil
	for index = #BBS.DamagePaintQueue, 1, -1 do
		if BBS.DamagePaintQueue[ index ].entity == entity then
			RTX.ReleasePreparedHashOnWriteJob(
				BBS.DamagePaintQueue[ index ],
				BBS.DamagePaintQueue[ index ].materialRecord
					and BBS.DamagePaintQueue[ index ].materialRecord.mask or nil )
			table.remove( BBS.DamagePaintQueue, index )
		end
	end
	for index = #BBS.DamageCompatibilityRefreshQueue, 1, -1 do
		if BBS.DamageCompatibilityRefreshQueue[ index ].entity == entity then
			table.remove( BBS.DamageCompatibilityRefreshQueue, index )
		end
	end
	BBS.DamageCompatibilityRefreshQueued[ entity ] = nil
end )

local function ReadRTXConfigForProbe( key )
	local config = _G.RemixConfig
	local getConfig = istable( config ) and config.GetConfigVariable or nil
	if not isfunction( getConfig ) then return "<unavailable>" end
	local ok, value = pcall( getConfig, key )
	return ok and tostring( value or "" ) or ( "<error: " .. tostring( value ) .. ">" )
end

local function BuildRTXGlobalProbeText()
	local lines = {
		"Procedural Bodygroup Destruction RTX probe",
		"addon_version=" .. tostring( BBS.Version ),
		"created=" .. os.date( "%Y-%m-%d %H:%M:%S" ),
		"frame=" .. tostring( FrameNumber() ),
		"rtx_detected=" .. tostring( RTX.IsClient() ),
		"rtx_detection_reason=" .. tostring( RTX.DetectionReason() ),
		RTX.HashOnWriteKey .. "=" .. ReadRTXConfigForProbe( RTX.HashOnWriteKey ),
		RTX.OMMIgnoreKey .. "=" .. ReadRTXConfigForProbe( RTX.OMMIgnoreKey ),
		"rtx.opacityMicromap.enable="
			.. ReadRTXConfigForProbe( "rtx.opacityMicromap.enable" ),
		"rtx.opacityMicromap.enableBinding="
			.. ReadRTXConfigForProbe( "rtx.opacityMicromap.enableBinding" ),
		"rtx.keepTexturesForTagging="
			.. ReadRTXConfigForProbe( "rtx.keepTexturesForTagging" ),
		"rtx.hashCollisionDetection.enable="
			.. ReadRTXConfigForProbe( "rtx.hashCollisionDetection.enable" ),
		"",
	}

	local resource = _G.RemixResource
	local getStats = istable( resource ) and resource.GetVramStats or nil
	if isfunction( getStats ) then
		local ok, stats = pcall( getStats )
		lines[ #lines + 1 ] = "[VRAM]"
		if ok and istable( stats ) then
			local keys = {}
			for key in pairs( stats ) do keys[ #keys + 1 ] = tostring( key ) end
			table.sort( keys )
			for _, key in ipairs( keys ) do
				lines[ #lines + 1 ] = key .. "=" .. tostring( stats[ key ] )
			end
		else
			lines[ #lines + 1 ] = "error=" .. tostring( stats )
		end
	else
		lines[ #lines + 1 ] = "[VRAM]\nunavailable"
	end

	local dumpRows = {}
	local remixMaterial = _G.RemixMaterial
	local dump = istable( remixMaterial )
		and remixMaterial.DumpAllTextureHashes or nil
	if isfunction( dump ) then
		local ok, rows = pcall( dump )
		if ok and istable( rows ) then dumpRows = rows end
	end
	lines[ #lines + 1 ] = ""
	lines[ #lines + 1 ] = "[Bridge-wide BBS texture pointers]"
	local bridgeCount = 0
	for _, row in pairs( dumpRows ) do
		if istable( row ) and string.find(
			RTX.NormalizeMaterialName( row.material ), "bbs_damage_mat_", 1, true ) then
			bridgeCount = bridgeCount + 1
			lines[ #lines + 1 ] = string.format(
				"material=%s texture=%s current_hash=%s",
				tostring( row.material ), tostring( row.texture ),
				tostring( row.hash ) )
		end
	end
	if bridgeCount == 0 then lines[ #lines + 1 ] = "<none>" end

	local entityCount, maskCount = 0, 0
	for entity, state in pairs( BBS.DamageStates or {} ) do
		if IsValid( entity ) then
			entityCount = entityCount + 1
			for submaterialIndex, mask in pairs( state.masks or {} ) do
				maskCount = maskCount + 1
				local hashes, hashError =
					RTX.ReadTextureHashArray( mask.materialName )
				local entries, bridgeError =
					RTX.ReadBridgeEntries( mask.materialName )
				lines[ #lines + 1 ] = ""
				lines[ #lines + 1 ] = string.format(
					"[Entity %d slot %d]", entity:EntIndex(), submaterialIndex )
				lines[ #lines + 1 ] = "model=" .. tostring( entity:GetModel() )
				lines[ #lines + 1 ] = "source_material=" .. tostring( mask.originalPath )
				lines[ #lines + 1 ] = "generated_material=!" .. tostring( mask.materialName )
				lines[ #lines + 1 ] = "render_target="
					.. tostring( mask.renderTargetName ) .. " "
					.. tostring( mask.width ) .. "x" .. tostring( mask.height )
				lines[ #lines + 1 ] = "source_submaterial_override="
					.. tostring( entity:GetSubMaterial( submaterialIndex ) )
				lines[ #lines + 1 ] = "current_hashes="
					.. ( #hashes > 0 and table.concat( hashes, "," ) or "<none>" )
				lines[ #lines + 1 ] = "current_hash_error=" .. tostring( hashError )
				lines[ #lines + 1 ] = "bridge_variant_count=" .. tostring( #entries )
				lines[ #lines + 1 ] = "bridge_error=" .. tostring( bridgeError )
				for _, entry in ipairs( entries ) do
					lines[ #lines + 1 ] = "bridge material=" .. entry.material
						.. " texture=" .. entry.texture .. " current_hash=" .. entry.hash
				end
				lines[ #lines + 1 ] = "refresh_count=" .. tostring( mask.rtxRefreshCount )
				lines[ #lines + 1 ] = "cache_invalidation_skipped="
					.. tostring( mask.rtxCacheInvalidationSkipped )
				lines[ #lines + 1 ] = "omm_protection_succeeded="
					.. tostring( mask.rtxOMMProtectionSucceeded )
				lines[ #lines + 1 ] = "omm_protection_input_hashes="
					.. tostring( mask.rtxOMMProtectionInputHashes )
				lines[ #lines + 1 ] = RTX.BuildIdentityHistoryText( mask )
			end
		end
	end
	lines[ #lines + 1 ] = ""
	lines[ #lines + 1 ] = string.format(
		"summary_entities=%d summary_masks=%d pending_hash_probes=%d bridge_rows=%d",
		entityCount, maskCount, table.Count( BBS.RTXDamageProbeQueue or {} ), bridgeCount )
	return table.concat( lines, "\n" ) .. "\n"
end

concommand.Add( "bbs_damage_clear", function()
	BBS.Log( "cleared transparent UV damage from %d entities", BBS.ClearAllDamage() )
end, nil, "Restore original submaterials and clear queued UV damage." )

concommand.Add( "bbs_damage_dump_last", function()
	if not BBS.LastHit then
		BBS.Log( "UV damage probe unavailable: shoot an enabled target first" )
		return
	end
	PrintDamageResult( BBS.LastHit )
end, nil, "Print affected eligible meshes, materials, and unique UV coordinates." )

concommand.Add( "bbs_damage_probe_material", function()
	local hit = BBS.LastHit
	local record = hit and hit.damageUV and hit.damageUV.materials
		and hit.damageUV.materials[ 1 ] or nil
	local mask = record and record.mask or nil
	if not mask then
		BBS.Log( "material probe unavailable: wait for an affected material to apply" )
		return
	end
	BBS.Log( "--- damaged material clone: source=%s original=%s shader=%s override=!%s rt=%s(%dx%d) base=%s alphaSource=%s preserveAlpha=%s alphaInit=%s vtfAlpha=%s format=%s flags=0x%08X ---",
		mask.materialSource, mask.originalPath, mask.originalShader,
		mask.materialName, mask.renderTargetName, mask.width, mask.height,
		mask.baseTextureName,
		tostring( mask.alphaStyleSource ), tostring( mask.preserveSourceAlpha ),
		tostring( mask.alphaInitialization ),
		tostring( mask.vtfMetadata and mask.vtfMetadata.hasAlpha ),
		tostring( mask.vtfMetadata and mask.vtfMetadata.imageFormat ),
		mask.vtfMetadata and mask.vtfMetadata.flags or 0 )
	BBS.Log( "  Advanced Material Editor: detected=%s material=%s override=%s preview=%s clientOwned=%s scope=%s effectiveParams=%d generatedTextures=%d appliedGenerated=%d resolveError=%s buildError=%s",
		tostring( mask.advancedMaterialEditor ),
		tostring( mask.advancedMaterialEditorMaterialName ),
		tostring( mask.advancedMaterialEditorOverride ),
		tostring( mask.advancedMaterialEditorPreview ),
		tostring( mask.advancedMaterialEditorClientOwned ),
		tostring( mask.advancedMaterialEditorRuleScope ),
		mask.advancedMaterialEditorParameterCount or 0,
		mask.advancedMaterialEditorGeneratedTextureCount or 0,
		mask.advancedMaterialEditorGeneratedTexturesApplied or 0,
		tostring( mask.advancedMaterialEditorResolveError ),
		tostring( mask.advancedMaterialEditorBuildError ) )
	BBS.Log( "  Advanced Bodygroup Tool: detected=%s identity=%s material=%s target=%s alphaComposited=%s alphaError=%s sourceSignature=%s directOwnership=%s liveTextures=%d liveMatrices=%d liveErrors=%s",
		tostring( mask.advancedBodygroupTool ),
		tostring( mask.advancedBodygroupToolIdentity ),
		tostring( mask.advancedBodygroupToolMaterialName ),
		tostring( mask.advancedBodygroupToolTargetName ),
		tostring( mask.advancedBodygroupToolAlphaComposited ),
		tostring( mask.advancedBodygroupToolAlphaError ),
		tostring( mask.editedSourceSignature ),
		tostring( mask.directMaterialOwnership ),
		mask.liveTextureObjectsApplied or 0,
		mask.liveMatrixObjectsApplied or 0,
		table.concat( mask.liveObjectErrors or {}, " | " ) )
	PrintGeneratedMaterialVMT( mask )
	PrintTable( mask.cloneParameters or {} )
end, nil, "Dump the exact sanitized VMT parameters used for the last material clone." )

concommand.Add( "bbs_damage_probe_rtx", function()
	file.CreateDir( "bbs_debug" )
	local path = "bbs_debug/rtx_probe_" .. os.date( "%Y%m%d_%H%M%S" ) .. ".txt"
	local output = BuildRTXGlobalProbeText()
	file.Write( path, output )
	BBS.Log( "RTX probe wrote garrysmod/data/%s", path )
	BBS.Log( "  OMM protected hashes=%d updates=%d pending probes=%d",
		#( BBS.RTXOpacityMicromapIgnore.orderedHashes or {} ),
		BBS.RTXOpacityMicromapIgnore.updateCount or 0,
		table.Count( BBS.RTXDamageProbeQueue or {} ) )
end, nil, "Write current RTX texture pointers, hashes, OMM state, and history." )

concommand.Add( "bbs_damage_status", function()
	local entityCount = 0
	local maskCount = 0
	local rtxDirectEntityCount = 0
	for entity, state in pairs( BBS.DamageStates ) do
		if IsValid( entity ) then
			entityCount = entityCount + 1
			maskCount = maskCount + table.Count( state.masks or {} )
			if state.rtxRenderOverrideInstalled
			and entity.RenderOverride == state.rtxRenderOverride then
				rtxDirectEntityCount = rtxDirectEntityCount + 1
			end
		end
	end
	local smoothing = DamageSmoothingSettings()
	BBS.Log( "UV damage status: materialFormat=%d bodygroupFilter=%d enabled=%s apply=%s layerLimit=%d forceNoCull=%s rtxDetected=%s rtxReason=%s rtxDirectEnabled=%s rtxDirectEntities=%d rtxOMMProtected=%d rtxProbeQueue=%d dumpBundles=%s validateCopy=%s printVMT=%s preview=%s entities=%d masks=%d paintQueue=%d eligibilityCache=%d templates=%d sharedCoverage=%d createdMaterials=%d maskResolution=%s expand=%.1f feather=%.1f blurPasses=%d seamUnwrap=%s projectionDepth=%d projectionTolerance=%.3f projectionCap=%d localBounds=%s batchRaster=%s",
		DAMAGE_MATERIAL_FORMAT, BODYGROUP_FILTER_FORMAT,
		tostring( GetBool( "bbs_damage_enabled", true ) ),
		tostring( GetBool( "bbs_damage_apply_materials", true ) ),
		math.max( GetInt( "bbs_damage_layer_limit", 0 ), 0 ),
		tostring( GetBool( "bbs_damage_force_nocull", true ) ),
		tostring( RTX.IsClient() ),
		tostring( RTX.DetectionReason() ),
		tostring( GetBool( "bbs_damage_rtx_direct_override", true ) ),
		rtxDirectEntityCount,
		#( BBS.RTXOpacityMicromapIgnore.orderedHashes or {} ),
		table.Count( BBS.RTXDamageProbeQueue or {} ),
		tostring( GetBool( "bbs_damage_dump_debug", false ) ),
		tostring( GetBool( "bbs_damage_validate_copy", false ) ),
		tostring( GetBool( "bbs_damage_print_vmt", false ) ),
		tostring( GetBool( "bbs_damage_uv_preview", false ) ),
		entityCount, maskCount, #BBS.DamagePaintQueue,
		table.Count( BBS.HideableMeshCache ),
		table.Count( BBS.DamageMaterialTemplateCache ),
		table.Count( BBS.DamageSharedCoverage ), BBS.DamageMaterialSerial,
		"full-source",
		smoothing.expansion, smoothing.feather, smoothing.blurPasses,
		tostring( smoothing.unwrapSeams ), smoothing.projectionDepth,
		smoothing.projectionTolerance, smoothing.projectionMaxTriangles,
		tostring( smoothing.projectionLocalBounds ),
		tostring( smoothing.batchRaster ) )
end, nil, "Print UV damage cache, queue, and material state." )

concommand.Add( "bbs_damage_probe_bodygroups", function()
	local trace = LocalPlayer():GetEyeTrace()
	local entity = trace.Entity
	local targetEnabled, _, targetReason = BBS.IsDamageTargetEnabled( entity )
	if not targetEnabled then
		BBS.Log( "bodygroup probe: aim at an enabled target (%s)",
			tostring( targetReason ) )
		return
	end
	local meshData, _, meshError = BBS.GetCachedModelMeshes( entity, 0 )
	if not meshData then
		BBS.Log( "bodygroup probe mesh failure: %s", tostring( meshError ) )
		return
	end
	local analysis, analysisError = BBS.GetHideableMeshAnalysis( entity, meshData )
	if not analysis then
		BBS.Log( "bodygroup probe failed: %s", tostring( analysisError ) )
		return
	end
	BBS.Log( "bodygroup eligibility probe: selection=%s eligible=%d overrides=%d unresolvedOverrides=%d blockedByName=%d inspected=%d eligibleMeshes=%d/%d ownership=%s directGroups=%d compiledMeshes=%d comparisons=%d failed=%d ambiguous=%d",
		analysis.selection, #analysis.bodygroups,
		analysis.overriddenBodygroupCount or 0,
		analysis.unresolvedOverrideCount or 0,
		analysis.blockedBodygroupCount or 0,
		#( analysis.inspectedBodygroups or {} ), analysis.hideableMeshCount,
		#meshData.meshes,
		tostring( analysis.ownershipMode or "unknown" ),
		analysis.directOwnershipBodygroupCount or 0,
		analysis.compiledMeshCount or 0,
		analysis.comparisonCount, analysis.failedComparisons,
		analysis.ambiguousFingerprints )
	if analysis.compiledOwnershipError then
		BBS.Log( "  compiled bodypart ownership fallback: %s",
			tostring( analysis.compiledOwnershipError ) )
	end
	for _, bodygroup in ipairs( analysis.inspectedBodygroups or {} ) do
		BBS.Log( "  group=%d rawKey=%s(%s) name=%s selected=%d count=%d declared=%s hasBlank=%s overridden=%s blacklistBypassed=%s filterAllowed=%s eligible=%s owner=%s meshes=%s..%s compare=%s reason=%s blankOptions=[%s]",
			bodygroup.id, BodygroupHelpers.DebugRawValue( bodygroup.rawKey ),
			tostring( bodygroup.rawKeyType ), bodygroup.name,
			bodygroup.selected, bodygroup.count, tostring( bodygroup.declaredCount ),
			tostring( bodygroup.hasBlank ), tostring( bodygroup.overridden ),
			tostring( bodygroup.blacklistBypassed ), tostring( bodygroup.filterAllowed ),
			tostring( bodygroup.eligible ), tostring( bodygroup.ownershipSource ),
			tostring( bodygroup.compiledFirstMesh ),
			tostring( bodygroup.compiledLastMesh ),
			tostring( bodygroup.comparisonOption
				and bodygroup.comparisonOption.id ), tostring( bodygroup.filterReason ),
			BodygroupHelpers.BlankOptionSummary( bodygroup ) )
		for _, option in ipairs( bodygroup.submodels or {} ) do
			BBS.Log( "    option=%d name=%s blank=%s reason=%s inferred=%s valueType=%s",
				option.id, BodygroupHelpers.DebugSubmodelName( option.name ),
				tostring( option.blank ), tostring( option.reason ),
				tostring( option.inferred or false ), tostring( option.valueType ) )
		end
		for _, raw in ipairs( bodygroup.rawSubmodels or {} ) do
			BBS.Log( "      raw key=%s keyType=%s optionId=%s valueType=%s value=%s extractedName=%s",
				BodygroupHelpers.DebugRawValue( raw.key ), tostring( raw.keyType ), tostring( raw.id ),
				tostring( raw.valueType ), BodygroupHelpers.DebugRawValue( raw.value ),
				BodygroupHelpers.DebugRawValue( raw.name ) )
		end
	end
	for meshIndex, groupMap in pairs( analysis.meshGroups ) do
		local mesh = meshData.meshes[ meshIndex ]
		BBS.Log( "  mesh=%d material=%s changesWith=[%s]",
			meshIndex, mesh and mesh.material or "<missing>",
			table.concat( BodygroupHelpers.SortedNames( groupMap ), "," ) )
	end
	WriteBodygroupProbeBundle( {
		serial = 0,
		entityIndex = entity:EntIndex(),
		model = entity:GetModel(),
	}, analysis, "manual_console_command" )
end, nil, "Probe blank submodel options and eligible meshes on an enabled target." )
